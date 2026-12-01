const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');

const [templatePath, statePath] = process.argv.slice(2);
if (!templatePath || !statePath) {
  console.error('사용법: node terraform/aws/cicd/compare-iam.cjs <CDK template.json> <Terraform show -json>');
  process.exit(2);
}

const template = JSON.parse(readFileSync(templatePath, 'utf8'));
const state = JSON.parse(readFileSync(statePath, 'utf8'));
const resources = state.values.root_module.resources;
const roles = new Map(resources
  .filter(resource => resource.type === 'aws_iam_role')
  .map(({ values }) => [values.name, values]));
const policies = new Map(resources
  .filter(resource => resource.type === 'aws_iam_role_policy')
  .map(({ values }) => [values.role, values]));

function normalizedPolicy(document) {
  return {
    ...document,
    Statement: document.Statement.map(statement => ({
      ...statement,
      Action: [statement.Action].flat().sort(),
      ...(statement.Resource ? { Resource: [statement.Resource].flat().sort() } : {}),
    })),
  };
}

const baselineRoles = Object.values(template.Resources).filter(resource => resource.Type === 'AWS::IAM::Role');
const baselinePolicies = Object.values(template.Resources).filter(resource => resource.Type === 'AWS::IAM::Policy');
assert.equal(roles.size, baselineRoles.length);
assert.equal(policies.size, baselinePolicies.length);

for (const { Properties: expected } of baselineRoles) {
  const role = roles.get(expected.RoleName);
  assert(role, expected.RoleName);
  const trust = structuredClone(expected.AssumeRolePolicyDocument);
  trust.Statement[0].Principal.Federated = 'arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com';
  assert.equal(role.description, expected.Description);
  assert.equal(role.max_session_duration, expected.MaxSessionDuration);
  assert.deepEqual(normalizedPolicy(JSON.parse(role.assume_role_policy)), normalizedPolicy(trust), role.name);
  assert.deepEqual(role.tags, Object.fromEntries(expected.Tags.map(({ Key, Value }) => [Key, Value])), role.name);
}

for (const { Properties: expected } of baselinePolicies) {
  const name = template.Resources[expected.Roles[0].Ref].Properties.RoleName;
  const policy = policies.get(name);
  assert(policy, name);
  assert.equal(policy.name, expected.PolicyName);
  assert.deepEqual(normalizedPolicy(JSON.parse(policy.policy)), normalizedPolicy(expected.PolicyDocument), name);
}

const providers = resources.filter(resource => resource.type === 'aws_iam_openid_connect_provider');
const baselineProvider = Object.values(template.Resources).find(resource => resource.Type === 'AWS::IAM::OIDCProvider');
assert.equal(providers.length, baselineProvider ? 1 : 0);
if (baselineProvider) {
  assert.equal(providers[0].values.url.replace(/^https:\/\//, ''), new URL(baselineProvider.Properties.Url).host);
  assert.deepEqual(providers[0].values.client_id_list, baselineProvider.Properties.ClientIdList);
}

console.log(`CI/CD 동치 확인: 역할 ${roles.size}개, 인라인 정책 ${policies.size}개, 관리 OIDC 공급자 ${providers.length}개`);
