# 홈 K3s에서 피드한줌 검증

Ubuntu 서버의 Docker, K3s, 기본 `local-path` StorageClass를 사용한다. 앱 두 이미지의 빌드 런타임은 Java 27과 Node.js 26이다. 컨테이너 이미지는 서버에서 빌드해 K3s의 이미지 저장소로 가져온다.

## Kustomize 구성

`deploy/lan/kustomization.yaml`이 `feedhanjum` 네임스페이스와 아래 구성을 합친다.

| 경로 | 구성 |
| --- | --- |
| `apps/` | 프런트엔드, Spring `lan` 프로필을 사용하는 백엔드, Mailpit |
| `data/` | PostgreSQL과 초기화 SQL, PgBouncer, Redis |
| `observability/` | Collector, Loki, Mimir, Tempo, Grafana와 데이터 소스·대시보드·알림 설정 |

## 배포

저장소 루트에서 실행한다.

```bash
bash deploy/lan/deploy.sh
sudo k3s kubectl -n feedhanjum get pods,svc,pvc
```

배포 스크립트는 처음 실행할 때 PostgreSQL 관리자·앱 계정의 암호와 Web Push 키를 생성해 Kubernetes Secret에 넣는다. 다시 실행하면 기존 Secret과 PostgreSQL PVC를 사용한다. 백엔드는 `lan` Spring 프로필을 사용하고 PgBouncer의 트랜잭션 풀을 통해 PostgreSQL에 접속한다.

서버에서 현재 배포와 저장소 설정의 차이를 미리 보려면 실행한다.

```bash
sudo k3s kubectl diff -k deploy/lan
```

앱 이미지와 Secret이 이미 준비된 환경에서 매니페스트 변경만 적용하려면 `sudo k3s kubectl apply -k deploy/lan`을 실행한다.

## LAN 접속

서버의 LAN 주소에서 테스트용으로 프론트엔드 포트를 연다. 집 서버에서 K3s API 접속을 허용한 Windows PC와 같은 주소를 사용하는 예시다.

```bash
sudo ufw allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 18080 proto tcp
sudo k3s kubectl -n feedhanjum port-forward --address 172.30.1.84 svc/frontend 18080:8080
```

창을 열어둔 상태에서 Windows 브라우저로 `http://172.30.1.84:18080`에 접속한다. `/api/feedback/preference`에 JSON 응답이 오면 브라우저에서 프론트엔드 프록시를 거쳐 백엔드에 도달한 것이다. 사이트와 API는 동일한 주소를 사용한다.

LAN 백엔드는 HTTP 프록시가 전달한 `Host`의 포트로 요청 출처를 판정한다. 이 프로필에서는 브라우저와 API가 같은 출처를 사용한다.

이메일 전송은 클러스터 내부 Mailpit에 수집한다. 브라우저에서 인증 메일까지 확인할 경우 같은 방식으로 Mailpit 서비스의 8025 포트를 별도의 LAN 포트에 연결할 수 있다. Google OAuth와 OpenAI는 이 환경에서 테스트 자격 증명으로 구성되어 있다. LAN의 HTTP 주소에서 브라우저 Web Push와 PWA 기능을 확인하려면 신뢰하는 HTTPS 구성이 필요하다.

검증 창을 닫으면 포트 포워딩이 종료된다. 추가로 만든 UFW 규칙은 다음 명령으로 정리할 수 있다.

```bash
sudo ufw delete allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 18080 proto tcp
```

`feedhanjum` 네임스페이스에는 애플리케이션, 내부 전용 Service, 검증용 데이터가 있다. PostgreSQL PVC는 노드의 로컬 스토리지에 있다. 기존 MySQL 배포에서 전환한 경우 PostgreSQL과 백엔드를 검증한 뒤 사용하지 않는 MySQL 리소스를 정리한다. 기존 데이터가 있다면 삭제 전에 별도로 백업하거나 이전한다.

## 관측성

Java OpenTelemetry SDK는 LAN 백엔드 컨테이너에서 Java agent를 통해 실행된다. 브라우저 JavaScript SDK는 동일 출처 API의 응답 시간과 트레이스, 네트워크·런타임 오류를 수집한다. API 트레이스는 `traceparent`로 백엔드와 연결된다. 브라우저는 프런트엔드 프록시의 `/telemetry/v1/` 경로로 전송하고, 백엔드는 클러스터 안에서 Collector로 직접 보낸다.

Collector는 메트릭을 Mimir, 로그를 Loki, 트레이스를 Tempo에 쓴다. 세 저장소에는 7일 보존 설정이 적용되며 데이터와 Grafana 상태는 로컬 PVC를 사용한다. Grafana의 데이터 소스, Feedhanjum 대시보드, 알림 규칙은 `deploy/lan/observability`에서 수정하고 같은 배포 스크립트로 적용한다.

서버의 SSH 셸에서 아래를 실행하면 Grafana 관리자 암호를 볼 수 있다.

```bash
sudo k3s kubectl -n feedhanjum get secret grafana-credentials -o jsonpath='{.data.admin-password}' | base64 -d
printf '\n'
```

Windows에서 Grafana를 검증할 때는 서버에서 임시 포트를 해당 PC에만 연다.

```bash
sudo ufw allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 13000 proto tcp
sudo k3s kubectl -n feedhanjum port-forward --address 172.30.1.84 svc/grafana 13000:3000
```

`http://172.30.1.84:13000`에 `admin`으로 로그인한다. 다른 창에서 피드한줌 UI를 사용해 실제 API 요청을 만든 뒤 Grafana의 **Feedhanjum Overview**와 **Alerting → Alert rules**를 확인한다. 메트릭이 표시되기까지 두 번 이상의 수집 주기가 걸릴 수 있다. 알림 상태는 Grafana에서 확인할 수 있다. 외부 알림 전송에는 별도 Grafana contact point와 notification policy가 필요하다.

검증이 끝나면 포트 포워딩을 종료하고 임시 규칙을 지운다.

```bash
sudo ufw delete allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 13000 proto tcp
```
