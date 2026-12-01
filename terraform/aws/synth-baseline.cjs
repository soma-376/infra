const { mkdirSync, readFileSync, readdirSync } = require('node:fs');
const { resolve } = require('node:path');
const { spawnSync } = require('node:child_process');

const [target, outputDir, overridesFile, ...extra] = process.argv.slice(2);
if (!['dev', 'prod', 'perf', 'cicd'].includes(target) || !outputDir || extra.length) {
  console.error('사용법: node terraform/aws/synth-baseline.cjs <dev|prod|perf|cicd> <빈 출력 경로> [CDK context JSON]');
  process.exit(2);
}

const root = resolve(__dirname, '../..');
const output = resolve(outputDir);
mkdirSync(output, { recursive: true });
if (readdirSync(output).length !== 0) {
  throw new Error('기준 합성에는 빈 출력 경로가 필요합니다.');
}

const account = '000000000000';
const region = 'ap-northeast-2';
const context = {
  ...JSON.parse(readFileSync(resolve(root, 'cdk.json'), 'utf8')).context,
  ...(target === 'dev' ? { devDeploymentProfile: 'config/dev/deployment.json' } : {}),
  ...(target === 'perf' ? {
    perfEnvironmentId: 'perf-proj348',
    perfProfile: 'profiles/perf/strimzi-fixed-v1.json',
  } : {}),
  ...(overridesFile ? JSON.parse(readFileSync(overridesFile, 'utf8')) : {}),
  env: target,
  [`availability-zones:account=${account}:region=${region}`]: ['a', 'b', 'c'].map(zone => region + zone),
};
const result = spawnSync(process.execPath, ['--import', 'tsx', 'bin/infra.ts'], {
  cwd: root,
  env: {
    PATH: process.env.PATH,
    CDK_DEFAULT_ACCOUNT: account,
    CDK_DEFAULT_REGION: region,
    CDK_OUTDIR: output,
    CDK_CONTEXT_JSON: JSON.stringify(context),
    AWS_CONFIG_FILE: '/dev/null',
    AWS_SHARED_CREDENTIALS_FILE: '/dev/null',
    AWS_EC2_METADATA_DISABLED: 'true',
  },
  stdio: 'inherit',
});
if (result.error) throw result.error;
process.exitCode = result.status ?? 1;
