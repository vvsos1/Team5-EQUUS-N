# 피드한줌 K3s GitOps

GitHub Actions가 프런트엔드와 백엔드 이미지를 GHCR에 빌드하고 digest를 출력한다. 배포할 digest는 LAN 오버레이에 커밋한다. Argo CD는 `modernize/k3s-lan` 브랜치의 오버레이를 읽고 `feedhanjum` 네임스페이스에 동기화한다.

Spring 설정 파일은 API, 워커, 스키마 Job에 ConfigMap으로 마운트한다. Nginx 설정과 브라우저에 공개되는 런타임 값도 별도의 ConfigMap으로 마운트한다. 두 이미지에는 이 설정 파일이 들어가지 않으며, 자격 증명은 기존 Secret을 통해 주입한다.

## 컨트롤러 설치

저장소 루트에서 K3s 서버의 관리자 계정으로 실행한다.

```bash
bash deploy/gitops/bootstrap.sh
k3s kubectl get namespace feedhanjum
```

`bootstrap.sh`가 Argo CD와 Sealed Secrets의 버전 및 설치 매니페스트 해시를 고정한다. Argo CD UI는 ClusterIP로 제공된다.

## 기존 Secret 봉인 및 복구

홈 K3s의 기존 앱, PostgreSQL, Grafana Secret을 같은 이름과 값으로 봉인한다. 이전에 생성한 키는 PostgreSQL과 웹 푸시 구독의 연속성을 위해 재사용한다. 아래 아카이브에는 서버에서 복호화 검증을 통과한 SealedSecret YAML 세 개가 들어간다. 로컬 작업 트리에서 아카이브를 해당 디렉터리에 푼다.

```bash
bash deploy/gitops/seal-existing.sh > feedhanjum-sealed.tar
tar -xf feedhanjum-sealed.tar -C deploy/gitops/lan/secrets
```

기존 Secret이 아직 컨트롤러 관리 대상이 아닌 서버에서는 첫 동기화 전에 채택용 애너테이션을 설정한다. `skip-set-owner-references`는 SealedSecret 삭제가 원본 Secret 삭제로 이어지지 않게 한다.

```bash
k3s kubectl -n feedhanjum annotate secret app-secrets postgres-credentials grafana-credentials \
  sealedsecrets.bitnami.com/managed=true \
  sealedsecrets.bitnami.com/skip-set-owner-references=true --overwrite
```

공개 저장소에는 `spec.encryptedData`를 담은 SealedSecret만 추가한다. Sealed Secrets 컨트롤러의 복호화 키는 접근을 제한한 별도의 암호화 백업에 저장한다. 서버를 재구축할 때 컨트롤러가 봉인 파일을 처리하기 전에 해당 키를 복원한다. 키 백업 절차는 [Sealed Secrets 공식 문서](https://github.com/bitnami-labs/sealed-secrets#how-can-i-do-a-backup-of-my-sealedsecrets)를 따른다.

## 이미지 승격과 첫 동기화

1. 공개 브랜치에서 도달 가능한 Git 이력에 평문 자격 증명이 있는지 확인한다. 노출된 자격 증명은 교체하고, 공개할 이력에서 해당 값을 제거한다.
2. 브랜치를 게시하고 Actions의 `Build LAN images` 실행 요약에서 두 digest를 가져온다. GHCR 패키지 공개 범위는 저장소 공개 범위와 별도로 관리한다. 비공개 패키지라면 워크로드와 스키마 Job에 클러스터의 읽기 전용 `imagePullSecrets`를 설정한다.
3. `deploy/gitops/lan/kustomization.yaml`의 두 `newTag: bootstrap-required`를 각 이미지의 `digest: sha256:…`로 바꾸고 커밋한다. API, 워커와 스키마 Job은 같은 백엔드 digest를 사용한다.
4. 첫 전환 전 PostgreSQL 데이터를 백업한다. 현재 배포가 API와 스케줄러를 한 Pod에서 실행하는 버전이면 유지보수 시간에 아래처럼 기존 백엔드를 먼저 내리고 종료를 확인한다. 새 API와 워커 전환 중 두 스케줄러가 동시에 작동하는 상황을 피할 수 있다.

   ```bash
   k3s kubectl -n feedhanjum scale deployment/backend --replicas=0
   k3s kubectl -n feedhanjum get pods
   ```

5. K3s 서버에서 Application을 등록하고 Argo CD의 Diff를 확인한 뒤 수동으로 Sync한다. 첫 Sync에서는 Prune 옵션을 해제한다. `deploy/lan/deploy.sh`를 사용하던 배포는 이 시점부터 Argo CD에서 관리한다.

   ```bash
   k3s kubectl apply -f deploy/gitops/application.yaml
   k3s kubectl -n argocd get application feedhanjum
   ```

   Argo CD는 SealedSecret, PostgreSQL·PgBouncer·Redis, 스키마 Job, API·프런트엔드, 워커 순으로 동기화한다. 스키마 Job이 실패하면 API와 워커 배포는 진행되지 않는다. 앱과 DB 연결, API 두 개, 워커 한 개를 확인한 후 이후 커밋에 대한 자동 동기화를 설정할 수 있다.

   ```bash
   k3s kubectl -n feedhanjum get deployment backend backend-worker frontend
   k3s kubectl -n feedhanjum get sealedsecrets,pvc
   ```
