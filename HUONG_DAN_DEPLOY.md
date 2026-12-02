# Hướng dẫn Deploy `trotot.online` (VPS chạy BE + FE + DB, PC Windows chạy AIService qua Tailscale)

Tài liệu này hướng dẫn triển khai hệ thống theo mô hình **tách tải thông minh**:
- **VPS Linux (`163.223.210.138`):** chạy hạ tầng Docker (`mysql`, `redis`, `rabbitmq`, `elasticsearch`, `mailhog`, `phpmyadmin`) + **Backend** + **Frontend (Nginx SSL)** chỉ với 1 lệnh `docker compose up -d --build`.
- **Máy Windows của bạn (có GPU):** chạy **AIService** (`:8000`) + **Ollama** (`:11434`).
- **Tailscale:** nối mạng riêng tư 2 chiều giữa VPS và máy Windows, không cần mở cổng MySQL (`3306`) hay AI (`8000`) ra Internet công cộng.

---

## Mục lục
1. [Kiến trúc kết nối qua Tailscale](#1-kiến-trúc-kết-nối-qua-tailscale)
2. [Chuẩn bị VPS Linux, Tên miền & SSL](#2-chuẩn-bị-vps-linux-tên-miền--ssl)
3. [Cài đặt Tailscale trên VPS và Máy Windows](#3-cài-đặt-tailscale-trên-vps-và-máy-windows)
4. [Cấu hình `.env` trên VPS & Đổi key VNPay](#4-cấu-hình-env-trên-vps--đổi-key-vnpay)
5. [Chỉnh Nginx trỏ `/ai/` về máy Windows & Deploy lên VPS](#5-chỉnh-nginx-trỏ-ai-về-máy-windows--deploy-lên-vps)
6. [Cấu hình & Chạy AIService trên Máy Windows](#6-cấu-hình--chạy-aiservice-trên-máy-windows)
7. [Quy trình CI/CD với GitHub Actions](#7-quy-trình-cicd-với-github-actions)
8. [Kiểm tra sau deploy & Xử lý sự cố](#8-kiểm-tra-sau-deploy--xử-lý-sự-cố)

---

## 1. Kiến trúc kết nối qua Tailscale

```text
Internet (HTTPS :443) → trotot.online (VPS 163.223.210.138)
  │
  ▼
Nginx (frontend container)
  ├── /          → Angular production-docker
  ├── /api/, /ws/→ http://backend:8080 (Spring Boot trên VPS)
  └── /ai/       ──(Tailscale VPN)──► http://<TAILSCALE_IP_WINDOWS>:8000/ai/
                                            │
                                            ▼
                                      AIService + Ollama (trên PC Windows)
                                            │
                                            ▼ (Tailscale VPN)
                                      MySQL :3306 trên VPS (<TAILSCALE_IP_VPS>:3306)
```

---

## 2. Chuẩn bị VPS Linux, Tên miền & SSL

### 2.1. Cài Docker, UFW, Certbot & Swap 4 GB trên VPS
*(Bỏ qua bước nào bạn đã làm xong rồi)*

```bash
rm -f /etc/apt/sources.list.d/mssql.list && apt update && apt upgrade -y
apt install -y git curl ufw certbot

# Cài Docker & Docker Compose
curl -fsSL https://get.docker.com | sh

# Tạo 4 GB Swap (bắt buộc cho VPS 4 GB RAM)
fallocate -l 4G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' | tee -a /etc/fstab

# Mở tường lửa công khai (chỉ SSH, HTTP, HTTPS)
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw enable
```

### 2.2. Xin chứng chỉ SSL cho `trotot.online`
*(Đảm bảo `nslookup trotot.online` và `nslookup www.trotot.online` đã trả về `163.223.210.138` và port 80 đang trống)*

```bash
certbot certonly --standalone -d trotot.online -d www.trotot.online --agree-tos -m email_cua_ban@gmail.com --non-interactive
```

Tự động gia hạn SSL mỗi ngày lúc 03:00 (`crontab -e`):
```cron
0 3 * * * certbot renew --quiet --pre-hook "docker stop rental-frontend" --post-hook "docker start rental-frontend"
```

---

## 3. Cài đặt Tailscale trên VPS và Máy Windows

### 3.1. Trên VPS Linux
```bash
curl -fsSL https://tailscale.com/install.sh | sh
tailscale up
```
Mở link hiện ra trên terminal để đăng nhập tài khoản Tailscale (Google/GitHub). Sau đó lấy IP Tailscale của VPS:
```bash
tailscale ip -4
# Ví dụ kết quả: 100.64.0.10  (ghi lại IP này là TAILSCALE_IP_VPS)
```

Cho phép kết nối MySQL (`3306`) **chỉ đi qua mạng nội bộ Tailscale** (an toàn tuyệt đối, bên ngoài không truy cập được):
```bash
ufw allow in on tailscale0 to any port 3306 proto tcp
```

### 3.2. Trên Máy Windows
1. Tải và cài **Tailscale for Windows** tại https://tailscale.com/download/windows.
2. Đăng nhập **cùng tài khoản Tailscale** với VPS.
3. Mở PowerShell kiểm tra IP Tailscale của máy Windows:
   ```powershell
   tailscale ip -4
   # Ví dụ kết quả: 100.64.0.20  (ghi lại IP này là TAILSCALE_IP_WINDOWS)
   ```
4. Thử ping từ Windows sang VPS để chắc chắn thông mạng: `ping 100.64.0.10`.

---

## 4. Cấu hình `.env` trên VPS & Đổi key VNPay

### 4.1. Đưa code lên `/opt/trotot` trên VPS
Trên VPS:
```bash
mkdir -p /opt/trotot && cd /opt/trotot
git clone <URL_REPO_DOANTOTNGHIEPFE> DOANTOTNGHIEPFE
git clone <URL_REPO_RentalManagement> RentalManagement
```

Từ PowerShell trên máy Windows, copy `docker-compose.yml` và `.env.example` lên VPS:
```powershell
scp E:\SpringBoot\DoAn\docker-compose.yml E:\SpringBoot\DoAn\.env.example root@163.223.210.138:/opt/trotot/
```

### 4.2. Tạo `/opt/trotot/.env` trên VPS
```bash
cd /opt/trotot
cp .env.example .env
nano .env
```

Các mục **bắt buộc phải sửa** trong `/opt/trotot/.env`:
1. **`MYSQL_BIND_IP=<TAILSCALE_IP_VPS>`** (ví dụ `100.64.0.10`) để máy Windows kết nối được vào MySQL qua Tailscale.
2. **Mật khẩu hạ tầng:** đổi `MYSQL_ROOT_PASSWORD`, `DB_PASSWORD`, `REDIS_PASSWORD`, `RABBITMQ_PASSWORD`.
3. **JWT Secret:** tạo bằng `openssl rand -base64 64` và điền vào `JWT_SECRET` (lát nữa copy **đúng chuỗi này** sang `AIService/.env` trên Windows).
4. **VNPay (key mới của bạn):**
   - `VNPAY_TMN_CODE=YOUR_NEW_TMN_CODE`
   - `VNPAY_HASH_SECRET=YOUR_NEW_HASH_SECRET`
   - `VNPAY_RETURN_URL=https://trotot.online/thanh-toan/ket-qua`
   - `VNPAY_QUERY_IP=163.223.210.138`
   - `VNPAY_PAYMENT_URL` / `VNPAY_QUERY_URL`: giữ sandbox nếu test, đổi sang production nếu chạy thật.
   - **Trên cổng Merchant VNPay:** cập nhật **IPN URL** thành `https://trotot.online/api/payments/vnpay/ipn` và **Return URL** thành `https://trotot.online/thanh-toan/ket-qua`.
5. **Cloudinary:** điền `APP_CLOUDINARY_CLOUD_NAME`, `APP_CLOUDINARY_API_KEY`, `APP_CLOUDINARY_API_SECRET`.
6. **MapTiler:** trên dashboard MapTiler Cloud, thêm `https://trotot.online/*` và `https://www.trotot.online/*` vào Allowed Origins.

---

## 5. Chỉnh Nginx trỏ `/ai/` về máy Windows & Deploy lên VPS

### 5.1. Sửa `DOANTOTNGHIEPFE/nginx.conf`
Trong [nginx.conf](../DOANTOTNGHIEPFE/nginx.conf) (trên repo `DOANTOTNGHIEPFE` hoặc trực tiếp trên VPS trước khi push), sửa dòng `proxy_pass` ở block `location /ai/` thành IP Tailscale của máy Windows:

```nginx
    location /ai/ {
        proxy_pass http://<TAILSCALE_IP_WINDOWS>:8000/ai/;
        ...
```
*(Ví dụ: `proxy_pass http://100.64.0.20:8000/ai/;`. Nhớ `git commit && git push` lên GitHub để các lần CI/CD sau không bị ghi đè mất.)*

### 5.2. Chạy toàn bộ BE + FE + Hạ tầng trên VPS bằng 1 lệnh
```bash
cd /opt/trotot
docker compose up -d --build
```
*(Vì `ai-service` và `ollama` đã đặt `profiles`, lệnh này trên VPS chỉ build & chạy `mysql`, `redis`, `rabbitmq`, `elasticsearch`, `mailhog`, `phpmyadmin`, `backend`, `frontend`.)*

### 5.3. Cấp quyền MySQL cho `ai_svc` (chỉ làm 1 lần đầu)
Chờ `rental-backend` khởi động xong (Flyway tự tạo bảng `rental_db`), rồi tạo database `rental_ai` và user `ai_svc`:

```bash
docker exec -i rental-mysql mysql -uroot -p"$(grep MYSQL_ROOT_PASSWORD /opt/trotot/.env | cut -d '=' -f2)" << 'EOF'
CREATE DATABASE IF NOT EXISTS rental_ai CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'ai_svc'@'%' IDENTIFIED BY 'CHANGE_ME_AI_SVC_PASS';
GRANT SELECT ON rental_db.* TO 'ai_svc'@'%';
GRANT ALL PRIVILEGES ON rental_ai.* TO 'ai_svc'@'%';
FLUSH PRIVILEGES;
EOF
```

---

## 6. Cấu hình & Chạy AIService trên Máy Windows

### 6.1. Chỉnh `AIService/.env` trên Windows
Mở `E:\SpringBoot\DoAn\AIService\.env`, cập nhật các dòng sau (thay `<TAILSCALE_IP_VPS>` bằng IP Tailscale của VPS):

```dotenv
CORE_DB_URL=mysql+pymysql://ai_svc:CHANGE_ME_AI_SVC_PASS@<TAILSCALE_IP_VPS>:3306/rental_db
AI_DB_URL=mysql+pymysql://ai_svc:CHANGE_ME_AI_SVC_PASS@<TAILSCALE_IP_VPS>:3306/rental_ai
JWT_ALG=HS512
JWT_SECRET=DUNG_CHUOI_JWT_SECRET_GIONG_HET_TREN_VPS
JWT_ISSUER=rental-management

LOCAL_LLM_BASE_URL=http://localhost:11434/v1
LOCAL_LLM_MODEL=qwen3:4b-instruct-2507-q4_K_M
LOCAL_LLM_API_KEY=ollama

CORS_ORIGINS=["https://trotot.online","https://www.trotot.online","http://localhost:4200"]
```

### 6.2. Khởi tạo `rental_ai` và Embeddings từ Windows (chỉ làm 1 lần đầu)
```powershell
Set-Location E:\SpringBoot\DoAn\AIService
.\.venv\Scripts\python.exe -m alembic upgrade head
.\.venv\Scripts\python.exe -m scripts.seed_demo_ai --users 1000
.\.venv\Scripts\python.exe -m scripts.build_embeddings
```

### 6.3. Mở Windows Firewall cho cổng `8000` (chỉ cho mạng Tailscale) & Chạy AI
Mở PowerShell với quyền **Administrator** (chạy 1 lần):
```powershell
New-NetFirewallRule -DisplayName "AIService Tailscale 8000" -Direction Inbound -LocalPort 8000 -Protocol TCP -RemoteAddress 100.64.0.0/10 -Action Allow
```

Chạy Ollama + AIService mỗi khi muốn bật AI cho `trotot.online`:
```powershell
Set-Location E:\SpringBoot\DoAn\AIService
docker compose up -d ollama
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```
*(Lưu ý `--host 0.0.0.0` để Nginx trên VPS gọi qua Tailscale vào được cổng `8000` của Windows.)*

---

## 7. Quy trình CI/CD với GitHub Actions

Với mô hình này:
- **FE (`DOANTOTNGHIEPFE`) & BE (`RentalManagement`):** Push lên `main` là tự động build check và deploy lên VPS.
- **AIService:** Push lên `main` chạy kiểm tra syntax trên GitHub (vì AI chạy trên máy Windows của bạn, chỉ cần `git pull` khi có code mới).

### 7.1. Tạo SSH Key trên VPS & Thêm Secrets vào GitHub
Trên VPS:
```bash
ssh-keygen -t ed25519 -C "github-actions-deploy" -f ~/.ssh/github_deploy -N ""
cat ~/.ssh/github_deploy.pub >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
cat ~/.ssh/github_deploy
```

Vào repo `DOANTOTNGHIEPFE` và `RentalManagement` trên GitHub → **Settings → Secrets and variables → Actions → New repository secret**:
- `VPS_HOST`: `163.223.210.138`
- `VPS_PORT`: `22`
- `VPS_USER`: `root`
- `VPS_SSH_KEY`: nội dung `~/.ssh/github_deploy`

### 7.2. `DOANTOTNGHIEPFE/.github/workflows/deploy.yml`
```yaml
name: Deploy Frontend to VPS

on:
  push:
    branches: [ main ]

jobs:
  build-and-deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: '22'
          cache: 'npm'
      - name: Build check
        run: |
          npm ci
          npm run build -- --configuration production-docker
      - name: Deploy to VPS
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: ${{ secrets.VPS_HOST }}
          username: ${{ secrets.VPS_USER }}
          key: ${{ secrets.VPS_SSH_KEY }}
          port: ${{ secrets.VPS_PORT }}
          script: |
            set -e
            cd /opt/trotot/DOANTOTNGHIEPFE && git pull origin main
            cd /opt/trotot && docker compose up -d --build frontend
            docker image prune -f
```

### 7.3. `RentalManagement/.github/workflows/deploy.yml`
```yaml
name: Deploy Backend to VPS

on:
  push:
    branches: [ main ]

jobs:
  build-and-deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with:
          distribution: 'temurin'
          java-version: '21'
          cache: 'maven'
      - name: Compile check
        run: |
          chmod +x mvnw
          ./mvnw compile -B
      - name: Deploy to VPS
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: ${{ secrets.VPS_HOST }}
          username: ${{ secrets.VPS_USER }}
          key: ${{ secrets.VPS_SSH_KEY }}
          port: ${{ secrets.VPS_PORT }}
          script: |
            set -e
            cd /opt/trotot/RentalManagement && git pull origin main
            cd /opt/trotot && docker compose up -d --build backend
            docker image prune -f
```

---

## 8. Kiểm tra sau deploy & Xử lý sự cố

### Checklist kiểm tra
1. Mở `https://trotot.online` → SSL hợp lệ, web load bình thường.
2. Kiểm tra từ VPS xem gọi được AI trên Windows qua Tailscale chưa:
   ```bash
   curl https://trotot.online/ai/health
   ```
   Cần thấy `core_db` và `ai_db` đều `UP`.
3. Thử chat AI trên web → kiểm tra terminal Uvicorn trên Windows nhận request và stream SSE về trình duyệt.
4. Thử thanh toán VNPay → redirect đúng về `https://trotot.online/thanh-toan/ket-qua` và IPN thành công.

### Lỗi thường gặp
| Hiện tượng | Nguyên nhân & Cách xử lý |
| --- | --- |
| `/ai/*` báo `502` hoặc `504` | Máy Windows đang tắt, Tailscale chưa bật, Uvicorn chưa chạy với `--host 0.0.0.0`, hoặc Windows Firewall chặn port `8000`. |
| AIService báo không kết nối được MySQL | Kiểm tra `MYSQL_BIND_IP` trong `/opt/trotot/.env` đã là IP Tailscale của VPS chưa, và đã chạy `ufw allow in on tailscale0 to any port 3306 proto tcp` chưa. |
| AI trả `401/403` | `JWT_SECRET` ở `/opt/trotot/.env` (VPS) và `AIService/.env` (Windows) chưa giống hệt nhau. |
| VNPay báo sai chữ ký (`97`) | Kiểm tra `VNPAY_TMN_CODE` và `VNPAY_HASH_SECRET` trong `/opt/trotot/.env`, sau đó chạy `docker compose up -d --force-recreate backend`. |
