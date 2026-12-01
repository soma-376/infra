# AWS 인프라 Terraform 전환

PROJ-348의 기준은 `develop`의 추적 선언과 새 CDK 합성이다. 이 디렉터리에서 AWS Emulator로 dev·prod·perf·CI/CD를 재현한다. 실제 인계 전에는 CDK와 기존 GitOps 게시 경로가 AWS 운영 소유권을 가진다. [ADR 0068](../../docs/adr/0068-stage-aws-infrastructure-in-terraform.md)

| Root | 입력과 출력 |
| --- | --- |
| `dev` | `config/dev/deployment.json`의 Strimzi main 프로필을 사용한다. `terraform output -json dev_outputs`는 기존 생성기와 DB 터널의 grouped JSON 형식이다. [dev 실행 안내](dev/README.md) |
| `prod` | 기본 입력은 HTTP 모드다. HTTPS는 `certificate_arn`과 `domain_name`을 받는다. ALB·CloudFront·Cognito 식별자를 출력한다. |
| `perf` | 프로필로 배포 묶음을 만들고 Terraform이 기존 이름의 CloudFormation 스택을 관리한다. [perf 실행 안내](perf/README.md) |
| `cicd` | GitHub OIDC 공급자를 생성한다. 기존 공급자는 `github_oidc_provider_arn`으로 참조하며 기존 출력 키로 역할 ARN 8개를 반환한다. |

dev·prod의 server-side Secret 생성과 DB 비밀값 참조는 좁은 CloudFormation 스택에서 처리한다. Terraform 상태와 출력에는 식별자와 메타데이터만 들어간다. dev Kubernetes 선언은 Helm과 Argo가 관리한다. 기존 프론트엔드의 별도 Terraform 상태는 [프론트엔드 안내](../../frontend/README.md)를 따른다.

prod ClickHouse의 EC2 종료 처리는 ECS capacity provider의 managed draining을 사용한다. 운영 인계 전 노드 교체 시 작업이 정상 종료되고 재배치되는지 검증한다.

## 검증

Terraform 1.13.5, Node.js, AWS CLI, Docker를 준비한다. CI와 같은 mock 검증은 `npm ci` 후 `bash terraform/aws/check.sh`로 실행한다. [공식 AWS Emulator Docker 안내](https://docs.aws.amazon.com/emulator/latest/userguide/getting-started-docker.html)

공식 패키지로 빌드한 로컬 이미지를 전달한다. `emulate.sh`는 실행마다 새 컨테이너와 임시 자격 증명·CA를 만들고 루프백 HTTPS 및 STS 계정 `000000000000`을 확인한다. 아래 예제는 CI/CD를 적용하고 CDK 기준과 비교한 뒤 재계획한다. 실행이 끝나면 컨테이너와 임시 상태를 제거한다.

```bash
bash terraform/aws/emulate.sh pulsemetry-aws-emulator:proj-348 9297 -- bash -euc '
  node terraform/aws/synth-baseline.cjs cicd "$PULSEMETRY_EMULATOR_TMP/cdk"
  root=terraform/aws/cicd
  state="$PULSEMETRY_EMULATOR_TMP/terraform.tfstate"
  terraform -chdir="$root" init -input=false -lockfile=readonly
  terraform -chdir="$root" apply -state="$state" -state-out="$state" -input=false -auto-approve
  terraform -chdir="$root" show -json "$state" > "$PULSEMETRY_EMULATOR_TMP/state.json"
  node "$root/compare-iam.cjs" "$PULSEMETRY_EMULATOR_TMP/cdk/DeployStack.template.json" \
    "$PULSEMETRY_EMULATOR_TMP/state.json"
  terraform -chdir="$root" plan -state="$state" -input=false -detailed-exitcode
'
```

CDK 기준을 합성할 때는 `node terraform/aws/synth-baseline.cjs <root> <빈 디렉터리> [context JSON]`을 사용한다. 합성 환경에는 테스트 계정과 고정한 서울 리전의 AZ만 공급한다. Kubernetes 렌더에 쓸 이미지와 Secret 버전 ID·Strimzi 메타데이터는 로컬 고정값을 사용한다. 기존 계정에서 발급한 인증서 ARN 대신 에뮬레이터에 등록한 임시 인증서를 사용한다.

AWS Emulator는 서비스별 지원 범위가 다르다. 생성·조회 API에서 읽힌 속성과 실제 워크로드의 동작을 각각 검증한다. 실제 IAM 권한 판정, RDS 연결, EKS 노드 기동·Pod Identity, WAF 트래픽 정책을 수락하려면 별도 환경이 필요하다. [AWS Emulator fidelity](https://docs.aws.amazon.com/emulator/latest/userguide/fidelity.html)

### PROJ-348 검증 기록

기준 커밋은 `0e6cd25`, AWS Emulator는 `1.0.978`이다. Terraform 1.13.5와 AWS provider 6.68.0을 사용했다.

| 환경 | 재현 결과 |
| --- | --- |
| CI/CD | Terraform에서 OIDC 생성과 기존 공급자 참조를 각각 적용했다. 두 경로 모두 CDK 합성의 역할 8개, 인라인 정책 7개, OIDC 구성과 일치했고 재계획 변경은 0건이었다. 원본 CDK 신규 생성 경로에서 에뮬레이터 CloudFormation이 OIDC 공급자의 `Ref`를 ARN 형식으로 반환하지 않아 역할 생성이 거부됐다. |
| dev | Terraform에서 지원 범위 187개를 적용해 VPC, RDS, S3, ACM·ALB, CloudWatch를 확인했고 같은 범위의 재계획은 변경 0건이었다. 원본 CDK Network의 IPv4 전체 egress 규칙 6개는 `InvalidPermission.Duplicate`로 거부됐다. 해당 규칙의 표현만 바꾼 임시 진단에서 Network와 원본 Data가 생성됐고, 원본 Edge는 `AWS::WAFv2::LoggingConfiguration`을 인식하지 못했다. Terraform mock과 출력 검증으로 공개 키 74개 및 같은 식별자의 values 13개를 대조했다. 에뮬레이터의 WAF 버전과 EKS 관리형 정책 지원은 [dev 검증 기록](dev/README.md)을 따른다. |
| prod | 원본 CDK와 Terraform 양쪽에서 Aurora PostgreSQL 16.13이 에뮬레이터 카탈로그에 없어 Data 적용이 중단됐다. 설정은 16.13을 유지한다. |
| perf | Strimzi Guardrail과 Evidence의 적용 및 재계획 변경 0건을 확인했다. MSK Evidence도 생성됐다. 전체 적용의 Network는 egress 중복으로 롤백됐으며 원본 Strimzi CDK에서도 같은 논리 ID에서 재현됐다. [perf 검증 세부 사항](perf/README.md) |

## 운영 관리권 인계

1. 대상 계정과 리전, 스택 상태와 리소스별 물리 ID를 대조한다. 각 리소스의 현재 소유자, Terraform 주소, import ID, 보존 정책, 복구 경로를 목록에 기록한다. 프론트엔드가 참조하는 계정 전역 OIDC 공급자, 기존 ECR·ACM처럼 외부에서 관리하는 입력, 데이터와 보존 대상 Secret을 별도로 확인한다.
2. 변경을 멈추고 CDK 배포 및 GitOps 게시 경로를 운영자 승인 아래 동결한다. CloudFormation 템플릿 및 스택 출력, DB·S3 백업, Terraform 상태를 해당 환경의 접근 제한된 위치에 보관한다. 새 Terraform 원격 상태는 잠금과 암호화를 사용하고 환경별 키를 부여한다.
3. 분리할 리소스의 `DeletionPolicy`·`UpdateReplacePolicy`를 설정하고 교체 없는 CloudFormation 변경 세트를 검토한다. 스택 export를 소비하는 경로를 먼저 정리한다. 리소스를 보존한 채 관리권을 분리한 후 실제 물리 ID로 Terraform import 전용 계획을 검토·적용한다. perf 호환 스택은 스택 자체를 인계하고 내부 리소스의 CloudFormation 소유권은 유지한다.
4. 상태를 새로 고친 계획에 리소스 생성·교체·삭제 및 예상 밖 변경이 없는지 확인한다. 데이터, 앱 엔드포인트, ALB/TLS, Kubernetes, 배포 역할을 점검한 뒤 신규 업데이트 경로를 활성화한다. dev에서는 Terraform plan·배포 증거의 계약 및 GitOps 게시 연결을 먼저 승인받는다.
5. 중단 시 현재 리소스 소유자와 물리 ID를 확인하고 추가 변경을 멈춘다. 관리권을 복원하려면 상태 백업과 검토된 CloudFormation 재등록 또는 Terraform 상태 복원 절차를 사용한다.

[CloudFormation 보존 정책](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-attribute-deletionpolicy.html) · [Terraform 리소스 import](https://developer.hashicorp.com/terraform/language/import/single-resource)
