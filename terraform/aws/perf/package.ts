import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { App } from 'aws-cdk-lib/core';
import { AssetManifestArtifact, CloudFormationStackArtifact } from 'aws-cdk-lib/cx-api';
import { synthPerf } from '../../../lib/perf/app';
import { parseOptions, required, run } from '../../../lib/perf/cli';
import { loadPerfConfig, PERF_STACK_IDS, perfInfraParameters } from '../../../lib/perf/config';
import { PERF_AVAILABILITY_ZONES } from '../../../lib/perf/network-stack';

const repositoryRoot = resolve(__dirname, '../../..');
const region = 'ap-northeast-2';
const stackNames = new Set<string>(Object.values(PERF_STACK_IDS));

interface Asset {
  readonly filename: string;
  readonly sha256: string;
  readonly contentType: string;
}

interface StackTemplate {
  Parameters?: Record<string, unknown>;
  Rules?: Record<string, unknown>;
  Resources: Record<string, { Type: string; Properties?: { Code?: Record<string, unknown> } }>;
}

/** Terraform의 의존 그래프와 assembly의 실제 CloudFormation 스택 간 의존성을 대조한다. */
function verifyStackDependencies(stack: CloudFormationStackArtifact, guardrail: boolean): string[] {
  const requiredDependencies: Record<string, string[]> = {
    [PERF_STACK_IDS.guardrail]: [],
    [PERF_STACK_IDS.evidence]: [],
    [PERF_STACK_IDS.network]: [],
    [PERF_STACK_IDS.data]: [PERF_STACK_IDS.network],
    [PERF_STACK_IDS.eks]: [PERF_STACK_IDS.evidence, PERF_STACK_IDS.network, PERF_STACK_IDS.data],
    [PERF_STACK_IDS.edge]: [PERF_STACK_IDS.network],
  };
  const expected = requiredDependencies[stack.stackName];
  if (guardrail && stack.stackName !== PERF_STACK_IDS.guardrail) expected.push(PERF_STACK_IDS.guardrail);
  const actual = stack.dependencies
    .filter(dependency => CloudFormationStackArtifact.isCloudFormationStackArtifact(dependency))
    .map(dependency => dependency.stackName)
    .sort();
  if (actual.join(',') !== expected.sort().join(',')) {
    throw new Error(`${stack.stackName}의 assembly와 Terraform 스택 의존성이 다르다`);
  }
  return actual;
}

/** CDK bootstrap 확인만 제거한다. AMI용 SSM 파라미터와 실제 리소스 참조는 보존한다. */
function removeBootstrapCheck(template: StackTemplate): void {
  delete template.Parameters?.BootstrapVersion;
  delete template.Rules?.CheckBootstrapVersion;
  if (template.Parameters && Object.keys(template.Parameters).length === 0) delete template.Parameters;
  if (template.Rules && Object.keys(template.Rules).length === 0) delete template.Rules;
  if (JSON.stringify(template).includes('"BootstrapVersion"')) {
    throw new Error('템플릿에 CDK bootstrap 버전 참조가 남아 있다');
  }
}

function main(): void {
  const options = parseOptions(process.argv.slice(2), [
    '--account', '--environment-id', '--profile', '--nat-gateways', '--msk-broker-volume-gib',
    '--certificate-arn', '--asset-bucket', '--output-dir',
  ], [], 'package.ts --account ACCOUNT --environment-id ID --profile PROFILE --asset-bucket BUCKET --output-dir DIR');
  const account = required(options, '--account');
  const assetBucket = required(options, '--asset-bucket');
  const outputDir = resolve(required(options, '--output-dir'));
  if (!/^[0-9]{12}$/.test(account) || !/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/.test(assetBucket)) {
    throw new Error('12자리 AWS 계정 ID와 유효한 S3 버킷 이름이 필요하다');
  }
  const output = { ok: false, created: false };
  const workDir = mkdtempSync(join(tmpdir(), 'perf-terraform-'));
  try {
    const assemblyDir = join(workDir, 'assembly');
    const cdkJson = JSON.parse(readFileSync(join(repositoryRoot, 'cdk.json'), 'utf8'));
    const app = new App({
      outdir: assemblyDir,
      autoSynth: false,
      context: {
        ...cdkJson.context,
        [`availability-zones:account=${account}:region=${region}`]: [...PERF_AVAILABILITY_ZONES],
        perfEnvironmentId: required(options, '--environment-id'),
        perfProfile: required(options, '--profile'),
        perfNatGateways: options['--nat-gateways']?.[0],
        perfMskBrokerVolumeGiB: options['--msk-broker-volume-gib']?.[0],
        perfCertificateArn: options['--certificate-arn']?.[0],
      },
    });
    const config = loadPerfConfig(app, repositoryRoot);
    synthPerf(app, { env: { account, region }, config });
    const assembly = app.synth();
    if (assembly.manifest.missing?.length) {
      throw new Error('perf 합성에 외부 CDK context 조회가 필요하다');
    }

    mkdirSync(outputDir, { mode: 0o700 });
    output.created = true;
    const assetPrefix = `proj348/perf/${config.environmentId}`;
    const assets: Record<string, Asset> = {};
    const stacks: Record<string, {
      template: string;
      tags: Record<string, string>;
      dependencies: string[];
    }> = {};
    const packagedZips = new Map<string, string>();

    function writeAsset(bytes: Buffer, extension: 'zip' | 'json', contentType: string): string {
      const sha256 = createHash('sha256').update(bytes).digest('hex');
      const filename = `${sha256}.${extension}`;
      const key = `${assetPrefix}/${filename}`;
      if (!Object.hasOwn(assets, key)) {
        writeFileSync(join(outputDir, filename), bytes, { flag: 'wx', mode: 0o600 });
        assets[key] = { filename, sha256, contentType };
      }
      return key;
    }

    for (const stack of assembly.stacks) {
      if (!stackNames.has(stack.stackName) || Object.keys(stack.parameters).length || stack.terminationProtection) {
        throw new Error(`지원하지 않는 perf 스택 설정: ${stack.stackName}`);
      }
      const dependencies = verifyStackDependencies(stack, Boolean(config.budget));
      const stackZips = new Map<string, string>();
      for (const dependency of stack.dependencies.filter(AssetManifestArtifact.isAssetManifestArtifact)) {
        if (Object.keys(dependency.contents.dockerImages ?? {}).length) {
          throw new Error(`${stack.stackName}에 지원하지 않는 Docker asset이 있다`);
        }
        for (const { source, destinations } of Object.values(dependency.contents.files ?? {})) {
          if (source.path === stack.templateFile && source.packaging === 'file') continue;
          if (!source.path || !/^asset\.[0-9a-f]{64}$/.test(source.path) || source.packaging !== 'zip') {
            throw new Error(`${stack.stackName}에 지원하지 않는 파일 asset이 있다`);
          }
          let key = packagedZips.get(source.path);
          if (key === undefined) {
            const zipPath = join(workDir, `${source.path}.zip`);
            execFileSync('python3', [join(__dirname, 'package-zip.py'), join(assemblyDir, source.path), zipPath]);
            key = writeAsset(readFileSync(zipPath), 'zip', 'application/zip');
            packagedZips.set(source.path, key);
          }
          for (const destination of Object.values(destinations)) {
            stackZips.set(`${destination.bucketName}/${destination.objectKey}`, key);
          }
        }
      }
      const template: StackTemplate = stack.template;
      removeBootstrapCheck(template);
      for (const resource of Object.values(template.Resources)) {
        if (resource.Type !== 'AWS::Lambda::Function') continue;
        const code = resource.Properties?.Code;
        if (!code || !Object.hasOwn(code, 'S3Bucket')) continue;
        const key = stackZips.get(`${code.S3Bucket}/${code.S3Key}`);
        if (!key) throw new Error(`${stack.stackName} Lambda의 S3 파일이 assembly에 없다`);
        code.S3Bucket = assetBucket;
        code.S3Key = key;
      }
      stacks[stack.stackName] = {
        template: writeAsset(Buffer.from(JSON.stringify(template)), 'json', 'application/json'),
        tags: stack.tags,
        dependencies,
      };
    }
    writeFileSync(join(outputDir, 'bundle.json'), JSON.stringify({
      schemaVersion: 1,
      account,
      region,
      assetBucket,
      provenance: { profilePath: config.profile.path, profileSha256: config.profile.sha256, parameters: perfInfraParameters(config) },
      assets,
      stacks,
    }, null, 2) + '\n', { flag: 'wx', mode: 0o600 });
    output.ok = true;
  } finally {
    if (output.created && !output.ok) rmSync(outputDir, { recursive: true, force: true });
    rmSync(workDir, { recursive: true, force: true });
  }
}

run(main);
