# 홈 K3s에서 피드한줌 검증

Ubuntu 서버의 Docker, K3s, 기본 `local-path` StorageClass를 사용한다. 앱 두 이미지의 빌드 런타임은 Java 27과 Node.js 26이다. 컨테이너 이미지는 서버에서 빌드해 K3s의 이미지 저장소로 가져온다.

## 배포

저장소 루트에서 실행한다.

```bash
bash deploy/lan/deploy.sh
sudo k3s kubectl -n feedhanjum get pods,svc,pvc
```

배포 스크립트는 처음 실행할 때 PostgreSQL 관리자·앱 계정의 암호와 Web Push 키를 생성해 Kubernetes Secret에 넣는다. 다시 실행하면 기존 Secret과 PostgreSQL PVC를 사용한다. 백엔드는 PgBouncer의 트랜잭션 풀을 통해 PostgreSQL에 접속한다.

## LAN 접속

서버의 LAN 주소에서 테스트용으로 프론트엔드 포트를 연다. 집 서버에서 K3s API 접속을 허용한 Windows PC와 같은 주소를 사용하는 예시다.

```bash
sudo ufw allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 18080 proto tcp
sudo k3s kubectl -n feedhanjum port-forward --address 172.30.1.84 svc/frontend 18080:8080
```

창을 열어둔 상태에서 Windows 브라우저로 `http://172.30.1.84:18080`에 접속한다. `/api/feedback/preference`에 JSON 응답이 오면 브라우저에서 프론트엔드 프록시를 거쳐 백엔드에 도달한 것이다. 사이트와 API는 동일한 주소를 사용한다.

이메일 전송은 클러스터 내부 Mailpit에 수집한다. 브라우저에서 인증 메일까지 확인할 경우 같은 방식으로 Mailpit 서비스의 8025 포트를 별도의 LAN 포트에 연결할 수 있다. Google OAuth와 OpenAI는 이 환경에서 테스트 자격 증명으로 구성되어 있다. LAN의 HTTP 주소에서 브라우저 Web Push와 PWA 기능을 확인하려면 신뢰하는 HTTPS 구성이 필요하다.

검증 창을 닫으면 포트 포워딩이 종료된다. 추가로 만든 UFW 규칙은 다음 명령으로 정리할 수 있다.

```bash
sudo ufw delete allow in on wlx588694f07974 from 172.30.1.40 to 172.30.1.84 port 18080 proto tcp
```

`feedhanjum` 네임스페이스에는 애플리케이션, 내부 전용 Service, 검증용 데이터가 있다. PostgreSQL PVC는 노드의 로컬 스토리지에 있다. 기존 MySQL 배포에서 전환한 경우 PostgreSQL과 백엔드를 검증한 뒤 사용하지 않는 MySQL 리소스를 정리한다. 기존 데이터가 있다면 삭제 전에 별도로 백업하거나 이전한다.
