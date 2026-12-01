import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { test } from 'node:test';

const account = '000000000000';
const bucket = 'pulsemetry-proj348-perf-assets';
const root = resolve(__dirname, '../../..');
const certificate = `arn:aws:acm:ap-northeast-2:${account}:certificate/11111111-1111-1111-1111-111111111111`;

function options(profile: string, output: string, ...extra: string[]): string[] {
  return ['--import', 'tsx', join(__dirname, 'package.ts'),
    '--account', account, '--environment-id', 'perf-proj348', '--asset-bucket', bucket,
    '--profile', `profiles/perf/${profile}.json`, '--output-dir', output, ...extra];
}

function build(profile: string, output: string, ...extra: string[]) {
  execFileSync(process.execPath, options(profile, output, ...extra), { cwd: root, stdio: 'pipe' });
  return JSON.parse(readFileSync(join(output, 'bundle.json'), 'utf8'));
}

function readTemplate(bundle: any, output: string, stackName: string) {
  const { filename } = bundle.assets[bundle.stacks[stackName].template];
  return JSON.parse(readFileSync(join(output, filename), 'utf8'));
}

test('Strimzi HTTPS 묶음은 스택 소유권과 정리 Lambda를 보존하며 재현 가능하다', () => {
  const directory = mkdtempSync(join(tmpdir(), 'perf-package-test-'));
  try {
    const output = join(directory, 'first');
    const bundle = build('strimzi-fixed-v1', output, '--certificate-arn', certificate);
    assert.deepEqual(build('strimzi-fixed-v1', join(directory, 'second'), '--certificate-arn', certificate), bundle);
    assert.deepEqual(Object.keys(bundle.stacks).sort(), [
      'PerfDataStack', 'PerfEdgeStack', 'PerfEksStack', 'PerfEvidenceStack', 'PerfGuardrailStack', 'PerfNetworkStack',
    ]);
    assert.deepEqual(bundle.stacks.PerfEdgeStack.dependencies, ['PerfGuardrailStack', 'PerfNetworkStack']);
    assert.deepEqual(bundle.stacks.PerfEksStack.dependencies, [
      'PerfDataStack', 'PerfEvidenceStack', 'PerfGuardrailStack', 'PerfNetworkStack',
    ]);
    for (const stack of Object.values(bundle.stacks) as { tags: Record<string, string> }[]) {
      assert.equal(stack.tags['pulsemetry:perf-environment'], 'perf-proj348');
    }
    for (const asset of Object.values(bundle.assets) as { filename: string; sha256: string }[]) {
      const actual = createHash('sha256').update(readFileSync(join(output, asset.filename))).digest('hex');
      assert.equal(actual, asset.sha256);
    }
    const guardrail = readTemplate(bundle, output, 'PerfGuardrailStack');
    assert.equal(guardrail.Outputs.PerfDeadlineSeconds.Value, '86400');
    const cleanup = (Object.values(guardrail.Resources) as any[])
      .find(resource => resource.Type === 'AWS::Lambda::Function' && resource.Properties.Handler === 'driver.handler');
    assert.equal(cleanup.Properties.Code.S3Bucket, bucket);
    const zip = bundle.assets[cleanup.Properties.Code.S3Key];
    assert.equal(zip.contentType, 'application/zip');
    const members = execFileSync('python3', ['-m', 'zipfile', '-l', join(output, zip.filename)], { encoding: 'utf8' });
    assert.match(members, /driver\.py/);
    assert.match(members, /kubernetes\.py/);
    const eks = readTemplate(bundle, output, 'PerfEksStack');
    assert.equal(eks.Parameters.BootstrapVersion, undefined);
    assert.ok((Object.values(eks.Parameters) as { Type: string }[])
      .some(parameter => parameter.Type === 'AWS::SSM::Parameter::Value<AWS::EC2::Image::Id>'));
    assert.equal(readTemplate(bundle, output, 'PerfEdgeStack').Outputs.PerfCertificateArn.Value, certificate);
    assert.equal(JSON.parse(eks.Outputs.PerfInfraParameters.Value).gatewayHttps, 'https://perf-api.pulsemetry.co.kr');
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test('호환 MSK 구성은 NAT·브로커 볼륨 override와 evidence 보존을 유지한다', () => {
  const directory = mkdtempSync(join(tmpdir(), 'perf-package-test-'));
  try {
    const output = join(directory, 'msk');
    const bundle = build('fixed-v1', output, '--nat-gateways', '2', '--msk-broker-volume-gib', '200');
    assert.deepEqual(Object.keys(bundle.stacks).sort(), [
      'PerfDataStack', 'PerfEksStack', 'PerfEvidenceStack', 'PerfNetworkStack',
    ]);
    assert.equal(bundle.stacks.PerfEvidenceStack.tags['pulsemetry:perf-environment'], undefined);
    assert.equal(bundle.provenance.parameters.natGateways, 2);
    assert.equal(bundle.provenance.parameters.mskBrokerVolumeGiB, 200);
    const data = readTemplate(bundle, output, 'PerfDataStack');
    assert.ok((Object.values(data.Resources) as { Type: string }[])
      .some(resource => resource.Type === 'AWS::MSK::Cluster'));
    const evidence = readTemplate(bundle, output, 'PerfEvidenceStack');
    const bucket = (Object.values(evidence.Resources) as { Type: string; DeletionPolicy: string }[])
      .find(resource => resource.Type === 'AWS::S3::Bucket');
    assert.equal(bucket?.DeletionPolicy, 'Retain');
    const rejected = spawnSync(process.execPath, options('strimzi-fixed-v1', join(directory, 'invalid'),
      '--msk-broker-volume-gib', '200'), { cwd: root, encoding: 'utf8' });
    assert.notEqual(rejected.status, 0);
    assert.match(rejected.stderr, /Strimzi 프로필은 perfMskBrokerVolumeGiB를 받지 않는다/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
