# perf Terraform 재현

[ADR 0068](../../../docs/adr/0068-stage-aws-infrastructure-in-terraform.md)에 따라 Terraform이 기존 이름의 CloudFormation 스택을 관리한다. `package.ts`는 현재 perf 합성 로직과 프로필 검증을 호출하고, CloudFormation 템플릿과 Lambda ZIP을 SHA-256 이름으로 저장한다. Terraform은 두 종류의 파일을 버킷에 게시한 뒤 스택을 의존 순서대로 생성한다.

## 입력과 로컬 검증

저장소 루트에서 실행한다. Node.js와 `npm ci`로 설치한 의존성, Python 3, Terraform이 필요하다. 아래 버킷과 출력 디렉터리는 이번 에뮬레이터 실행에서 준비한 값으로 바꾼다.

```sh
node --import tsx terraform/aws/perf/package.ts \
  --account 000000000000 \
  --environment-id perf-proj348 \
  --profile profiles/perf/strimzi-fixed-v1.json \
  --asset-bucket pulsemetry-proj348-perf-assets \
  --output-dir /tmp/proj348-perf-bundle

node --import tsx --test terraform/aws/perf/package.test.ts
terraform -chdir=terraform/aws/perf init
terraform -chdir=terraform/aws/perf validate
terraform -chdir=terraform/aws/perf test \
  -var=bundle_dir=/tmp/proj348-perf-bundle \
  -var=asset_bucket=pulsemetry-proj348-perf-assets
```

내부 경로의 Strimzi는 위 입력으로 재현한다. 같은 계정·서울 리전의 ACM ARN을 `--certificate-arn`으로 넘기면 `PerfEdgeStack`을 추가한다. 과거 MSK는 `--profile profiles/perf/fixed-v1.json`을 쓰며 `--nat-gateways`와 `--msk-broker-volume-gib`를 받을 수 있다. 현재 Strimzi의 NAT 수는 기준 예산 정책과 일치해야 한다.

에뮬레이터 적용에는 서울 리전의 빈 artifact 버킷과 EKS 릴레이의 공개 AMI를 가리키는 에뮬레이터 SSM 파라미터가 필요하다. v1.0.978에는 `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-6.1-arm64`가 있다. HTTPS도 재현하려면 해당 ACM 인증서가 에뮬레이터에 있어야 한다. 버킷은 perf 자원 정리 범위 밖에 둔다. 묶음·로컬 상태는 한 번의 재현마다 새로 준비한다.

## 스택 출력과 수명

- `stack_ids`에는 CloudFormation의 스택 ARN이, `stack_outputs`에는 기존 output 이름으로 실제 값이 나온다. `provenance`에는 프로필 SHA와 perf 배포 입력이 나온다. 기존 values·provisional·resolved 도구는 이 스택의 `describe-stacks` 결과를 그대로 읽는다.
- 현행 Strimzi의 독립 TTL 정리는 스택의 소유 태그와 고정 이름을 사용한다. TTL 종료 뒤에는 같은 구성으로 apply하면 지워진 스택을 다시 만들 수 있으므로, 삭제 상태를 확인하고 이번 로컬 상태와 에뮬레이터를 폐기한다.
- 운영 소유권 인계는 [ADR 0068](../../../docs/adr/0068-stage-aws-infrastructure-in-terraform.md)의 후속 단계다. 이번 root는 로컬 AWS Emulator 계정을 사용한다.

## AWS Emulator v1.0.978 검증 결과

| 입력 | Terraform 결과 |
| --- | --- |
| 내부 Strimzi | plan 14개 생성. S3 객체 8개와 Guardrail·Evidence 스택 생성. Network는 별도 IPv4 전체 egress 규칙 9개에서 `InvalidPermission.Duplicate`로 롤백. |
| 내부 MSK | plan 11개 생성. S3 객체 6개와 Evidence 스택 생성. Network는 같은 유형의 규칙 8개에서 롤백. |
| Strimzi Guardrail·Evidence 한정 | S3 객체와 두 스택을 적용한 뒤 같은 범위의 두 번째 plan에서 변경 0개. Lambda의 `python3.13`·ARM64·`driver.handler`와 Guardrail 출력 이름 조회 성공. |

별도 에뮬레이터에서 재작성 전 Strimzi CDK 합성 템플릿을 CloudFormation API로 적용했을 때도 동일한 Network 논리 ID 9개가 실패했다. 이 사례에서는 Data·EKS 단계에 도달하지 못했다. HTTPS 경로는 패키징 테스트에서 확인했다. TTL 실행과 Kubernetes 런타임 검증은 후속이다.
