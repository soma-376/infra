import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { dump } from 'js-yaml';
import { collectOutputs, generateValues, parseRuntimeValues } from '../../../scripts/eks-values.mjs';
import deployment from '../../../lib/dev/deployment-profile.cjs';

const [baseline, outputFile, ...extra] = process.argv.slice(2);
if (!baseline || !outputFile || extra.length) {
  throw new Error('사용법: node terraform/aws/dev/verify-outputs.mjs <CDK 기준 합성 경로> <Terraform dev_outputs JSON>');
}

const stackNames = ['DevDataStack', 'DevEdgeStack', 'DevEksStack', 'DevNetworkStack'];
const outputs = JSON.parse(readFileSync(outputFile, 'utf8'));
assert.deepEqual(Object.keys(outputs).sort(), stackNames);

const cfnDocument = { Stacks: stackNames.map(stack => {
  const template = JSON.parse(readFileSync(join(baseline, `${stack}.template.json`), 'utf8'));
  // PublishOutput은 CloudFormation 스택 간 참조 구현에만 쓰인다.
  const keys = Object.keys(template.Outputs ?? {}).filter(key => !key.startsWith('PublishOutput')).sort();
  assert.deepEqual(Object.keys(outputs[stack]).sort(), keys, `${stack} 공개 출력 키`);
  return {
    StackName: stack,
    Outputs: keys.map(OutputKey => ({ OutputKey, OutputValue: outputs[stack][OutputKey] })),
  };
}) };

const profile = deployment.readDeploymentProfile(fileURLToPath(new URL('../../../config/dev/deployment.json', import.meta.url)));
const runtime = parseRuntimeValues(readFileSync(profile.runtimeValuesPath, 'utf8'));
const registry = '000000000000.dkr.ecr.ap-northeast-2.amazonaws.com/soma-376';
const digest = 'sha256:' + 'a'.repeat(64);
const imageNames = { enrollment: 'enrollment-api', ingest: 'telemetry-ingest', gateway: 'telemetry-gateway', dashboard: 'dashboard-api' };
const images = Object.fromEntries(Object.entries(imageNames).map(([key, name]) => [key, `${registry}/${name}@${digest}`]));
const strimziNames = ['soma-376-dev-telemetry-cluster-ca-cert',
  ...['gateway', 'ingest', 'topic-admin', 'offset-admin'].map(role => `pulsemetry-${role}-main`)];
const strimziMetadata = JSON.stringify({
  items: strimziNames.map((name, index) => ({
    metadata: { name, namespace: 'pulsemetry-dev', uid: `fixture-${index}`, resourceVersion: '123' },
  })),
});

assert.deepEqual(collectOutputs(outputs), collectOutputs(cfnDocument));
const render = document => generateValues(document, images, runtime, undefined, undefined, profile, strimziMetadata);
const migrated = render(outputs);
const previous = render(cfnDocument);
assert.equal(Object.keys(migrated).length, 13);
assert.deepEqual(Object.keys(migrated).sort(), Object.keys(previous).sort());
for (const name of Object.keys(migrated)) {
  const serialize = value => dump(value, { noRefs: true, lineWidth: -1 });
  assert.equal(serialize(migrated[name]), serialize(previous[name]), name);
}
console.log('dev 공개 출력 74개와 같은 물리 식별자의 values 13개가 일치합니다.');
