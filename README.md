# fifa23ios

ตัวเปิดเกม ปุ่มสัมผัสภาษาไทย และขั้นตอนสร้างแอป FIFA 23 Legacy Edition (Switch) สำหรับ iPad และ iPhone
ฐานคือ [touchline23](https://github.com/ohxiaoguang/touchline23) (MIT)

- `fifa23/` โค้ดและภาพของเรา ซึ่ง `patch_source.sh` ใส่ลงใน touchline23 ก่อนสร้าง
- `.github/workflows/fifa23.yml` สร้างแอปเมื่อ push ไฟล์ใน `fifa23/` ที่ branch `main` หรือกดรันเอง แอปไปอยู่ใน release ของ `fifa23build` (ส่วนตัว)

Secrets ที่ต้องมี: `RELEASE_TOKEN` (อ่าน release ของ `pes2017-build-private` และเขียน release ของ `fifa23build`) และ `FIFA23_PROD_KEYS`

ห้ามใส่ไฟล์เกม คีย์ หรือรูป QR ใน repo นี้ แอปที่สร้างมีโค้ดเกมอยู่ จึงใช้เองเท่านั้น ไม่แจก
