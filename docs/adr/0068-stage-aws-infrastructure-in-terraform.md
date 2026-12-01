# 0068. AWS 인프라의 Terraform 구성을 마련한 뒤 관리권을 이전한다.

## Status

Accepted (PROJ-348, 선언 전환)

## Context

AWS 사용 지원 종료 이후의 클라우드 이전을 준비한다. 현재 백엔드 AWS 인프라는 CDK로 관리하며 프론트엔드는 독립된 Terraform 상태를 사용한다. dev에서는 AWS 리소스와 Kubernetes 선언의 관리 주체가 다르다. perf의 TTL 정리와 부하 시험 결과는 실제 CloudFormation 스택 ID를 사용한다.

## Decision

- develop의 추적 설정과 새 CDK 합성을 기준으로 dev·prod·perf·CI/CD의 Terraform 구성을 만든다. 개별 서비스 구현은 AWS provider에 둔다. 차기 클라우드 선택은 별도 결정이다.
- dev·prod·CI/CD는 Terraform AWS 리소스로 옮긴다. 서버 측 Secret 생성과 배포 시점의 동적 참조에 CloudFormation을 사용한다. Terraform에는 ARN과 메타데이터만 전달한다.
- perf에서는 Terraform이 CloudFormation 스택을 관리한다. 기존 스택 이름, 소유 태그, 출력과 정리 순서를 유지한다.
- AWS Emulator의 격리된 상태에서 기준과 전환 구성을 검증한다. 실제 인계까지 현행 CDK 배포와 GitOps 게시 경로가 운영 소유권을 유지한다. 프론트엔드 Terraform 상태와 Kubernetes의 Helm·Argo 관리 경계를 보존한다.

## Alternatives Considered

- AWS에서 바로 관리권을 이전하면 물리 ID 대조, 상태 백업과 보존 적용이 필요하다. 선언 이식부터 검증한다.
- perf를 네이티브 Terraform 리소스로 옮기려면 TTL 정리와 부하 시험 결과 형식을 함께 변경해야 한다. 이번 단계에서는 기존 계약을 유지한다.

## Consequences/Tradeoffs

### Positive

- 기존 서비스의 경계와 입력을 검증하면서 Terraform 전환을 리뷰할 수 있다.

### Negative

- 인계 전에는 선언이 두 곳에 존재한다. 운영 환경에서는 CDK만 적용한다.
- 실제 AWS 동작과 관리권 인계에는 에뮬레이터 검증 이후 별도 수락이 필요하다.

## Follow-up

- 계정별 물리 ID를 대조하고 상태를 백업한 뒤 CloudFormation 보존 및 분리와 Terraform import 계획을 검토한다.
- dev 게시 경로를 전환할 때 새 plan과 배포 증거 계약을 문서 허브에 반영한다.
