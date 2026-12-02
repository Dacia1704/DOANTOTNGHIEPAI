# Bộ Câu Hỏi & Trả Lời Bảo Vệ Đồ Án — AI Service

Tài liệu tổng hợp các câu hỏi thường gặp và câu hỏi phản biện cho phần **AIService** (Chatbot tìm phòng & Hệ thống gợi ý cá nhân hóa) trong hệ thống Rental Management.

---

## Phần 1: Kiến trúc tổng quan & Tích hợp hệ thống

### 1. Tại sao tách `AIService` thành một service Python (FastAPI) riêng thay vì viết chung trong Spring Boot?
* **Hệ sinh thái AI/ML:** Python hỗ trợ tốt các thư viện như `sentence-transformers`, `numpy`, `FastAPI`, `PyJWT` để nạp model embedding vào RAM, tính toán vector và stream SSE bất đồng bộ.
* **Scale độc lập:** `AIService` cần tài nguyên RAM/GPU cho Ollama (`qwen3:4b-instruct-2507-q4_K_M`) và embedding (`intfloat/multilingual-e5-small`), trong khi Spring Boot tập trung xử lý nghiệp vụ CRUD, thanh toán VNPay và WebSocket.
* **Cô lập lỗi (Fault Isolation):** Nếu LLM local chậm hoặc gặp sự cố, hệ thống nghiệp vụ chính vẫn hoạt động bình thường.

### 2. `AIService` kết nối database như thế nào để đảm bảo an toàn dữ liệu nghiệp vụ?
Hệ thống sử dụng kiến trúc **2 schema tách biệt** (cấu hình tại `app/config.py`):
* **`rental_db` (Core DB):** Tài khoản MySQL `ai_svc` **chỉ có quyền đọc (read-only)** các bảng nghiệp vụ (tin đăng, phòng, tiện ích, tỉnh/phường, hồ sơ tenant, lịch sử xem/lưu/liên hệ).
* **`rental_ai` (AI DB, quản lý riêng bằng Alembic):** Quyền đọc/ghi để lưu vector embedding (`listing_embeddings`), lịch sử chat (`ai_conversations`, `ai_messages`), log gọi LLM (`llm_call_logs`), log gợi ý & sự kiện (`recommendation_requests`, `recommendation_events`, `ai_feedback`), và quota (`ai_usage_daily`, `ai_chat_leases`, `ai_user_locks`).

### 3. Xác thực người dùng giữa Spring Boot và `AIService` hoạt động ra sao?
* Trong `app/core/security.py`, `AIService` dùng chung `JWT_SECRET` (thuật toán `HS512`, issuer `rental-management`) với Spring Boot để xác thực `access` token.
* Ngoài kiểm tra chữ ký và thời hạn token, service kiểm tra `status == "ACTIVE"` và đối chiếu `authVersion` trong `rental_db` (có cache TTL 30 giây qua `AuthVersionCache`) để chặn kịp thời các token đã bị thu hồi hoặc tài khoản bị khóa.

---

## Phần 2: Chatbot tìm phòng & LLM Gateway

### 4. Luồng xử lý một câu hỏi chat (`POST /ai/chat`) diễn ra qua những bước nào?
Quy trình trong `app/api/chat.py` và `app/chat/service.py`:
1. **Kiểm tra quota & lease đồng thời** (`reserve_chat`): Giới hạn 30 lượt/ngày/user và tối đa 3 request chạy song song/user.
2. **Tiền xử lý nhanh (không tốn LLM):**
   * **Small Talk** (`app/chat/small_talk.py`): Chỉ khớp toàn câu (ví dụ *"xin chào"*, *"cảm ơn"*) để không bỏ sót điều kiện trong câu như *"alo, tìm phòng dưới 3tr"*.
   * **Profile Routing** (`app/chat/profile.py`): Nhận diện câu hỏi xem hồ sơ cá nhân hoặc nhờ tư vấn chung theo hồ sơ của tenant đang đăng nhập.
3. **EXTRACT (Trích xuất ý định & bộ lọc):** Gọi LLM qua Gateway để chuyển câu tiếng Việt tự nhiên thành JSON (`intent` + `SearchFilters`). Sau đó chạy `apply_explicit_filters()` để hậu xử lý các trường hợp model nhỏ dễ nhầm:
   * Giá đơn không kèm từ chỉ hướng tăng (vd: *"tầm 2tr5"*) luôn gán vào `price_max`.
   * Bắt câu phủ định tiện ích (vd: *"không cần điều hòa"*).
   * Tránh nhầm *"tủ lạnh"* thành *"bình nước nóng"*.
   * Suy luận số người ở (vd: *"hai vợ chồng"* → `2`, *"1 mình"* → `1`).
4. **Gộp ngữ cảnh nhiều lượt (`merge_filters`):** Gộp bộ lọc mới vào `filters_json` của lượt trước (giá trị mới thắng giá trị cũ; đổi tỉnh thì xóa phường thuộc tỉnh cũ; tự gỡ biên giá/diện tích cũ nếu gây mâu thuẫn).
5. **Tìm kiếm SQL & Nới điều kiện thông minh (`app/chat/search.py`, `app/chat/suggestions.py`):**
   * Chỉ lấy tin `PUBLISHED` còn hạn và phòng `AVAILABLE`.
   * Nếu không có kết quả khớp hoàn toàn, hệ thống nới từng bước: khu vực lân cận tối đa `5 km` từ centroid phường (cùng tỉnh), giá tối đa `20%` (không quá `500.000đ`), diện tích tối đa `15%` (không quá `5 m²`), đồng thời ghi chú rõ phần chênh lệch.
6. **COMPOSE (Sinh câu trả lời qua SSE):** Stream từng token về frontend kèm danh sách card phòng (chỉ đưa tối đa 5 phòng rút gọn cho LLM soạn lời, không đưa số điện thoại).

### 5. Tại sao chọn `qwen3:4b-instruct-2507-q4_K_M` chạy local qua Ollama và thiết kế chuỗi Fallback 3 tầng?
* **Model Local:** Bản `qwen3:4b-instruct-2507-q4_K_M` (quantize 4-bit) chạy ổn định trên GPU tầm trung (RTX 3050), hỗ trợ tiếng Việt tốt và phản hồi nhanh hơn bản Thinking.
* **Gateway 3 tầng (`app/chat/llm/gateway.py`):** **Local (Ollama) → External (Gemini/Anthropic) → Rules (`RulesProvider`)**:
  * Chuyển tầng khi lỗi kỹ thuật (timeout, JSON sai, giá trị vô lý) **hoặc** khi Local trả về `CLARIFY` / `OUT_OF_SCOPE` / rỗng bộ lọc để API ngoài diễn giải tự nhiên hơn.
  * **Circuit Breaker (`app/chat/llm/breaker.py`):** 3 lỗi trong 60 giây sẽ mở mạch trong 60 giây (hết cooldown cho phép 1 request thăm dò half-open).
  * **RulesProvider (`app/chat/llm/rules_provider.py`):** Tầng cuối dùng regex và danh mục từ DB, đảm bảo hệ thống **không bao giờ chết hẳn** khi mất mạng và Ollama tắt.

### 6. Làm sao đảm bảo quyền riêng tư khi fallback ra API ngoài (Gemini/Anthropic)?
* Hồ sơ cá nhân (`tenant_profiles`) chỉ xử lý nội bộ trong code Python, **không gửi cho LLM**.
* Trước khi gọi `ExternalProvider`, Gateway chạy `sanitize()` (`app/chat/sanitize.py`) để che số điện thoại, email và số CCCD (9 hoặc 12 số) thành `[ẩn]`.
* Có cờ `ALLOW_EXTERNAL_FALLBACK` để bật/tắt hoàn toàn và `EXTERNAL_DAILY_CAP` (mặc định 2.000 lượt/ngày) để kiểm soát ngân sách.

---

## Phần 3: Hệ thống gợi ý (Recommendation) & Embedding

### 7. Thuật toán gợi ý phòng hoạt động như thế nào? Công thức tính điểm ra sao?
Quy trình trong `app/recommend/service.py` và `app/recommend/scoring.py` gồm 3 pha:
1. **Lọc cứng (`hard_filter_pass`):** Loại bỏ các phòng thiếu tiện ích bắt buộc, khoảng cách vượt `1.5 × max_distance_km` (nếu có tọa độ điểm mốc), hoặc giá vượt ngưỡng `price_tolerance_pct`.
2. **Chấm điểm kết hợp (Hybrid Scoring):**
   $$\text{Score} = 0.50 \times \text{profile} + 0.35 \times \text{behavior} + 0.10 \times \text{freshness} + 0.05 \times \text{boost}$$
   * **`profile`:** Trung bình có trọng số của Giá (`0.30`), Vị trí (`0.25`, dùng khoảng cách Haversine nếu có tọa độ mốc hoặc khớp phường/tỉnh), Tiện ích ưu tiên (`0.20`), Diện tích (`0.15`), Loại phòng (`0.10`). Nếu chọn `top_priority`, thành phần tương ứng nhân `1.5` rồi chuẩn hóa lại. Nếu `occupants > max_occupants`, điểm profile bị giảm một nửa.
   * **`behavior`:** Tích vô hướng (Cosine similarity do vector đã chuẩn hóa L2) giữa `user_vector` và vector tin đăng.
   * **`freshness`:** $\exp(-\text{số ngày} / 30)$ — ưu tiên tin mới.
   * **`boost`:** Điểm cộng nhỏ từ `priority_level` của gói dịch vụ (tối đa 5% tổng điểm để tránh tin quảng cáo không phù hợp lấn át kết quả).
3. **Tái xếp hạng đa dạng hóa (`mmr_rerank` trong `app/recommend/rerank.py`):** Dùng MMR (Maximal Marginal Relevance) với $\lambda = 0.7$ để cân bằng giữa độ liên quan và độ đa dạng, tránh trả về các phòng trùng lặp/cùng dãy trọ.

### 8. Vector hành vi người dùng (`user_vector`) được xây dựng thế nào và xử lý Cold-Start ra sao?
* Trong `app/recommend/user_vector.py`, hệ thống gộp 3 loại tương tác với trọng số tăng dần: **Xem (`VIEW`) = 1.0**, **Lưu (`SAVE`) = 3.0**, **Liên hệ (`CONTACT`) = 5.0**.
* Áp dụng suy giảm theo thời gian: $w = w_{\text{kind}} \times \exp(-\text{age\_days} / 14)$ để ưu tiên hành vi gần đây, sau đó tính trung bình có trọng số và chuẩn hóa L2.
* **Xử lý Cold-Start:** Khi user chưa có tương tác (`user_vector is None`), hệ thống tự động dồn trọng số `0.35` của `behavior` sang `profile` (thành `0.85`), đảm bảo user mới vẫn có gợi ý sát hồ sơ.

### 9. Tại sao dùng `intfloat/multilingual-e5-small` và tại sao KHÔNG đưa giá phòng vào văn bản embedding?
* `intfloat/multilingual-e5-small` (384 chiều) hỗ trợ đa ngôn ngữ (bao gồm tiếng Việt) tốt, gọn nhẹ để chạy trên CPU độc lập với Ollama.
* Trong `app/embeddings/text_builder.py`, văn bản embedding chỉ gồm: Tiêu đề, Loại phòng, Phường/Tỉnh, Tiện ích và 500 ký tự đầu Mô tả — **không đưa giá vào**. Lý do là mô hình embedding biểu diễn con số (như "2.500.000" vs "2.800.000") rất kém về ngữ nghĩa; việc so khớp giá được xử lý chính xác bằng toán học ở hàm `_range_score`.
* Dùng `content_hash` (SHA-256) để chỉ embed lại tin có nội dung thay đổi, và background task tự động reload vector mỗi 60 giây.

---

## Phần 4: Đánh giá hiệu năng & Câu hỏi phản biện

### 10. Đánh giá chất lượng Chatbot và Recommendation bằng cách nào?
* **Chatbot (`scripts/evaluate_chat.py`):** Chạy bộ test `data/chat_eval.jsonl` để đo độ chính xác trích xuất bộ lọc/intent và độ trễ giữa `rules`, `local` và `external`.
* **Recommendation (`scripts/evaluate_recsys.py`):** Dùng **Offline Holdout** trên các tương tác `SAVE`/`CONTACT` — giữ lại tin tương tác gần nhất làm nhãn kiểm tra (không đưa vào `user_vector` và chỉ xét tin đăng trước thời điểm tương tác). Đo bằng **Recall@K** và **NDCG@K** để so sánh `profile_only`, `profile_behavior` và `full`. Kết quả lưu vào bảng `ai_eval_runs`.

### 11. Nếu chatbot bị "ảo giác" (hallucination) — bịa ra phòng không có thật hoặc báo sai giá thì xử lý thế nào?
* Hệ thống **không dùng LLM để tự nhớ hay tìm phòng**. Toàn bộ dữ liệu phòng đều được truy vấn trực tiếp bằng SQL từ `rental_db`.
* LLM ở bước `COMPOSE` chỉ diễn đạt lại danh sách tối đa 5 phòng thật được truyền vào prompt.
* Thẻ phòng (card) hiển thị trên UI được frontend dựng trực tiếp từ **event JSON của backend** qua SSE, không phụ thuộc vào văn bản LLM sinh ra.

### 12. Hướng phát triển tiếp theo của `AIService`?
* Kết hợp **Hybrid Search** (vector similarity + SQL filter) ngay trong luồng chatbot cho các truy vấn mô tả trừu tượng (vd: *"phòng yên tĩnh, nhiều ánh sáng gần trường học"*).
* Khai thác dữ liệu log từ `POST /ai/events` (`IMPRESSION`, `CLICK`, `SAVE`, `CONTACT`) và `POST /ai/feedback` (`UP`/`DOWN`) để tối ưu trọng số xếp hạng (Learning-to-Rank).
* Đồng bộ embedding theo sự kiện (event-driven) qua RabbitMQ từ Spring Boot thay vì chạy job định kỳ.
