# dev AWS Terraform

`config/dev/deployment.json`의 서울 리전 Strimzi main profile에서 Network, Data, Edge, EKS의 AWS 구성을 재현한다. Helm과 Argo CD는 NodePool과 애플리케이션을 계속 관리한다. RDS의 기존 비밀번호 동적 참조와 서버 측 생성 Secret은 별도 CloudFormation 스택에서 처리하고 Terraform에는 ARN과 endpoint만 전달한다.

기본 ACM ID는 추적된 profile에서 읽는다. AWS Emulator에서 HTTPS 리스너를 재현할 때 테스트 인증서를 가져오고 `emulator_certificate_ids`의 `default`, `additional`에 해당 UUID를 전달한다. 운영 배포와 GitOps는 ADR 0068의 인계 절차 전까지 기존 CDK를 사용한다.

중첩된 WAF 조건은 AWS provider의 `rule_json`을 사용한다. 인계 검증 때는 WebACL을 직접 조회해 규칙을 대조한다.

## 검증

```bash
terraform fmt -check -recursive terraform/aws/dev
terraform -chdir=terraform/aws/dev init -backend=false -input=false -lockfile=readonly
terraform -chdir=terraform/aws/dev validate
terraform -chdir=terraform/aws/dev test
```

`terraform output -json dev_outputs`의 스택별 키는 기존 CLI 입력 형식을 따른다. 새 CDK 합성의 공개 출력 키와 동일한 물리 식별자로 만든 13개 values의 바이트를 아래 검증기로 대조할 수 있다. Terraform의 실제 적용 output 또는 동일 스키마의 합성 fixture를 사용한다.

```bash
node terraform/aws/synth-baseline.cjs dev "<빈 CDK 결과 경로>"
node terraform/aws/dev/verify-outputs.mjs "<CDK 결과 경로>" "<dev_outputs JSON 경로>"
```

AWS Emulator 1.0.978에서는 dev 전체 plan을 실행했다. EKS에 필요한 AWS 관리형 정책 6개가 제공되지 않아 해당 역할 연결과 클러스터 적용이 중단됐다. WAF managed rule group은 `CommonRuleSet` 1.23, `KnownBadInputsRuleSet` 1.26, `SQLiRuleSet` 2.4가 제공되지 않아 WebACL 적용이 중단됐다. EC2 릴레이는 인스턴스 속성 읽기에서 리소스를 찾을 수 없다는 응답을 반환했다.
