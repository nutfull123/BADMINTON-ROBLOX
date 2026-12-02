# คู่มือเริ่มต้นทำงานร่วมกัน — BADMINTON-ROBLOX (ฉบับอัตโนมัติ)

## ภาพรวม 3 บรรทัด
1. **GitHub** เก็บโค้ดกลางเปิด 24 ชม. (แม้เครื่องเจ้าของปิด เพื่อนก็ดึงโค้ดและส่งงานได้ตลอด)
2. **Roblox Studio (Team Create)** เก็บฉาก โมเดล และ UI เปิด 24 ชม. (เข้าทำพร้อมกันได้)
3. **Claude Code + Hooks + GitHub Action** ใน repo นี้จะ **บังคับแตก branch อัตโนมัติ, เช็คไฟล์ชน, และอัปเดตตารางงานให้เอง** เวลาเพื่อนสั่งงาน AI ใน VS Code

---

## ส่วนที่ 1: เจ้าของโปรเจกต์ตั้งค่าครั้งเดียว

1. **เพิ่มเพื่อนเข้า GitHub**: ไปที่ Repo → `Settings` → `Collaborators` → `Add people` ใส่บัญชี GitHub เพื่อน
2. **เปิดห้อง Team Create บน Roblox**:
   - สร้าง **Roblox Group** (100 Robux) → เชิญเพื่อนเข้า Group และตั้งยศเป็น **Admin**
   - ใน Roblox Studio → `File → Publish to Roblox As...` (เลือก Creator เป็น Group) → เปิด **Team Create**
3. **ปักหมุดตารางงานอัตโนมัติ (Live Task Board)**:
   - เมื่อมี PR แรกเปิดขึ้น ระบบจะสร้าง Issue ชื่อ **`📋 Live Task Board — งานที่กำลังทำอยู่`** อัตโนมัติในแท็บ **Issues**
   - กด **Pin issue** ไว้บนหน้า Issues เพื่อให้ทุกคนเห็นตรงกัน 24 ชม.
   - *(ตัวเสริม)* ถ้าอยากได้บอร์ดแบบคอลัมน์ลากการ์ดด้วย: เปิดแท็บ **Projects** → `New project` → `Board` แล้วเปิด built-in workflow (`Item added to project` / `Pull request merged` / `Auto-add`) เพื่อผูกกับ repo นี้

---

## ส่วนที่ 2: เพื่อนติดตั้งครั้งเดียว (ถ้าแก้โค้ดด้วย VS Code + Claude)

> ถ้าเพื่อนทำแค่ฉาก/โมเดล/UI ใน Studio อย่างเดียว ลงแค่ **Roblox Studio** + เปิด **2FA** + กดเข้า **Group** ก็เริ่มทำใน Team Create ได้เลย

1. **VS Code + Extensions 3 ตัว**: ติดตั้ง [VS Code](https://code.visualstudio.com/) และลง Extension (`Ctrl+Shift+X` / Mac: `Cmd+Shift+X`):
   - `Claude Code` (ตัวที่เพื่อนใช้สั่งงาน AI)
   - `Luau Language Server` (JohnnyMorganz)
   - `Rojo - Roblox Studio Sync`
2. **Git และ GitHub CLI (`gh`) + Rokit**:
   - **บน Windows**:
     1. ลง [Git for Windows](https://git-scm.com/download/win) (กด Next ไปเรื่อย ๆ จนเสร็จ — จะได้ **Git Bash** มาด้วย)
     2. เปิด **PowerShell** แล้วรัน 3 คำสั่งนี้เพื่อลง `gh`, `Python 3.12` (สำหรับระบบแบ่งงาน Claude), และ `Rokit`:
        ```powershell
        winget install --id GitHub.cli
        winget install --id Python.Python.3.12
        irm https://raw.githubusercontent.com/rojo-rbx/rokit/main/scripts/install.ps1 | iex
        ```
     3. **ปิด PowerShell และ VS Code ทั้งหมด แล้วเปิด VS Code ใหม่ 1 ครั้ง**
     4. ใน VS Code กด `Ctrl+Shift+P` → พิมพ์ `Terminal: Select Default Profile` → เลือก **`Git Bash`** *(สำคัญ เพื่อให้ hook ทำงานได้)*
   - **บน Mac**: ลง Git (`git --version`), `brew install gh`, Python 3 (`python3 --version`), และ [Rokit](https://github.com/rojo-rbx/rokit) แล้วปิดเปิด VS Code ใหม่ 1 ครั้ง
3. **ตั้งค่า Git, ล็อกอิน GitHub และลงเครื่องมือ Luau 3 ตัว** (เปิด Terminal ใน VS Code ด้วย `Ctrl + ~`):
   ```bash
   git config --global user.name "ชื่อเล่นหรือชื่อ GitHub"
   git config --global user.email "อีเมลGitHub@example.com"
   gh auth login
   rokit add rojo-rbx/rojo@7.7.1 --global
   rokit add lune-org/lune@0.11.1 --global
   rokit add JohnnyMorganz/luau-lsp@1.70.1 --global
   ```
   *(ตอน `gh auth login` เลือก `GitHub.com` → `HTTPS` → `Yes` → `Login with a web browser`)*
4. **โหลดไฟล์ `globalTypes.d.luau`** *(พจนานุกรมคำสั่ง Roblox สำหรับตัวเช็คโค้ด `luau-lsp` — รัน 1 บรรทัดนี้โหลดตรงได้เลย)*:
   ```bash
   mkdir -p "$HOME/.local/share/luau-lsp" && curl -fsSL -o "$HOME/.local/share/luau-lsp/globalTypes.d.luau" https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
   ```
5. **Clone โปรเจกต์ & เปิดระบบป้องกันอัตโนมัติ (ทำครั้งเดียวในโฟลเดอร์โปรเจกต์)**:
   ```bash
   cd "$HOME/Documents"
   git clone https://github.com/nutfull123/BADMINTON-ROBLOX.git
   cd BADMINTON-ROBLOX
   lune setup
   rojo plugin install
   git config core.hooksPath .githooks
   ```
   เช็คความพร้อมด้วยการรัน `.githooks/pre-push` (ต้องขึ้น `All checks passed.`) แล้วเปิดโฟลเดอร์ `BADMINTON-ROBLOX` ใน VS Code ได้เลย
   > **ไม่ต้องลงสกิลหรือ agent เพิ่มเอง**: เมื่อ clone โปรเจกต์นี้มาแล้ว ใน `.claude/` มี Claude 3 โมเดล (`researcher` Haiku, `builder` Sonnet, `reviewer` Opus) และสกิลบังคับ 6 ตัว (`orchestrate`, `prompt-master`, `verification-before-completion`, `systematic-debugging`, `test-driven-development`, `ponytail`) ติดตั้งให้พร้อมใช้ในโปรเจกต์ทันที

---

## ส่วนที่ 3: แผนที่โซนไฟล์ (Scope Map)

ใช้บอก AI ให้ชัดว่าอยากให้แตะเฉพาะส่วนไหน เพื่อไม่ให้ลามไปชนงานคนอื่น:

| ระบบ / ฟีเจอร์ | ไฟล์ในขอบเขต |
|---|---|
| **ระบบคะแนน / กติกา BWF** | `src/shared/Rules.luau`, `tests/rules.spec.luau` |
| **หน้าตาป้ายคะแนนบนจอ (HUD)** | `src/client/MatchHud.client.luau`, `src/client/Hud.client.luau` |
| **ป้ายคะแนน 3D ในสนาม** | `src/server/CourtView.luau` |
| **การตี / ฟิสิกส์ลูกขนไก่ / บอท** | `src/shared/{Physics,Sim,Shots,Footwork,Assist,Bot,Rally}.luau` |
| **ปุ่มบังคับ / มุมกล้อง** | `src/shared/InputMap.luau`, `src/client/{MatchInput,MatchCamera}.client.luau` |
| **ร้านค้า / ไม้แบด / เอ็น** | `src/shared/{Equipment,EquipmentTuning,Economy}.luau`, `src/server/Shop.server.luau`, `src/client/ShopUI.client.luau` |
| **กรรมการ / VAR / โค้ชฝึกซ้อม** | `src/shared/{Officials,Drills}.luau`, `src/server/{OfficialsView,PracticeSession}.luau`, `src/client/Review.client.luau` |
| **สนาม / อาคาร / โมเดลไม้** | `src/shared/Venue.luau`, `src/server/{Arena,World.server,RacketModel}.luau` |

---

## ส่วนที่ 4: วิธีทำงานประจำวัน (เพื่อนแค่สั่ง Claude ตรง ๆ)

เวลาจะแก้โค้ด เพื่อนแค่เปิดโฟลเดอร์โปรเจกต์ใน VS Code แล้วสั่ง Claude ตรง ๆ โดยระบุขอบเขตให้ชัด เช่น:
> *"ช่วยแก้ระบบคะแนนดิวซ์ให้หน่อย ทำเฉพาะส่วนระบบคะแนนใน Rules.luau ไม่ต้องแตะ HUD นะ"*
> *(ถ้าเป็นงานหลายขั้นตอนหรือแก้หลายไฟล์ พิมพ์ `/orchestrate <งานที่ต้องการ>` ได้เลย — Claude จะแบ่งงานให้ `Haiku` ค้นคว้า, `Sonnet` เขียนโค้ด, `Opus` รีวิว พร้อมสรุปเป็นภาษาไทยให้เพื่อนกดอนุมัติก่อนรันจริง)*

**สิ่งที่ระบบจะทำให้เองอัตโนมัติ (เพื่อนไม่ต้องกดเอง):**
1. **เช็กก่อนทุกครั้ง & ถามยืนยันซ้ำทุกครั้งก่อนแก้ (ไม่เดา ไม่ข้าม)**: ทุกครั้งที่เพื่อนพิมพ์สั่งงานแก้โค้ด (ไม่ว่าจะสั่งกว้างหรือละเอียดแล้วก็ตาม) Claude จะยังไม่แก้โค้ดทันที แต่จะ:
   - เช็กโค้ดล่าสุดบน `origin/main`, เช็ก PR ที่เปิดอยู่/`.coord/PROGRESS.md` ว่าไฟล์ชนใครไหม, และเปิดดูไฟล์เป้าหมายก่อน
   - แล้วสรุปถามเพื่อนให้กดยืนยันก่อนลงมือทุกครั้ง: **คีย์เวิร์ด/ระบบที่ทำ**, **สิ่งที่จะแก้/ไม่แตะ**, **สถานะซิงก์/ไฟล์ชน**, และ **รายชื่อไฟล์ที่จะแก้** — พอเพื่อนตอบยืนยันแล้วถึงค่อยเริ่มแก้โค้ดจริง
2. **ซิงก์โค้ดล่าสุดก่อนเริ่มเสมอ + แตก Branch ให้เอง**: ก่อนเริ่มงานหรือทำต่อจากวันก่อน Claude จะดึงโค้ดล่าสุดจาก `origin/main` ให้ก่อนเสมอ (ถ้ายังอยู่บน `main` จะดึงแล้วแตก branch `friend/<ชื่องาน>`, ถ้าทำค้างบน branch เดิมอยู่แล้วจะอัปเดต `origin/main` ล่าสุดเข้า branch ให้ไม่ล้าหลัง) และ hook `.claude/hooks/guard-main.sh` จะกันไม่ให้แก้บน `main` ตรง ๆ
3. **เช็คงานชน + ประกาศขอบเขต**: AI จะเช็ค PR ที่เปิดอยู่และ `.coord/PROGRESS.md` ก่อน แล้วแจ้งรายชื่อไฟล์ที่จะแก้ให้ยืนยัน
4. **เปิด Draft PR + อัปเดตโค้ด & ตารางงานอัตโนมัติตลอด**: เมื่อเริ่มส่ง commit แรก AI จะเปิด Draft PR พร้อมกรอก `<!-- scope-files -->` → GitHub Action จะอัปเดตบอร์ด **`📋 Live Task Board — งานที่กำลังทำอยู่`** ให้ทันที และ AI จะ commit + push ความคืบหน้าขึ้น branch ให้สม่ำเสมอ (โดยเฉพาะก่อนหยุดทำ/ปิดคอม) เพื่อให้อีกคนเห็นโค้ดล่าสุดตลอด 24 ชม.
5. **ทดลองเล่นบนเครื่องตัวเอง (ไม่ชน Team Create หลัก)**:
   ```bash
   rojo build -o local-test.rbxl
   ```
   ดับเบิลคลิกไฟล์ `local-test.rbxl` เปิดเล่นใน Studio ได้เลย (ไฟล์ `.rbxl` ถูก ignore ไว้ไม่ขึ้น GitHub)
6. **เช็คคุณภาพก่อนส่งขึ้น GitHub**: ทุกครั้งที่ push ตัว hook `.githooks/pre-push` จะรัน `lune run tests/run`, `luau-lsp analyze`, และ `rojo build` ให้อัตโนมัติ
7. **ส่งงานพร้อมตรวจ**: บอก Claude ว่า *"เสร็จแล้ว ส่งงานให้ตรวจหน่อย"* → AI จะ push และเปลี่ยน PR เป็น Ready for review → ตารางงานย้ายไปช่อง **รอตรวจ/คุยกัน** อัตโนมัติ

---

## ส่วนที่ 5: กฎเหล็ก 6 ข้อ & เวลามีเหตุการณ์พิเศษ

1. **ห้ามแก้โค้ดของ Rojo (`First/Shared/Server/Client`) ใน Studio ตรง ๆ** — แก้ผ่าน VS Code/Git เท่านั้น
2. **ห้ามแก้บน `main` ตรง ๆ** — แยก branch เสมอ (`friend/...` หรือ `owner/...`)
3. **เทสต์ branch ส่วนตัวในไฟล์ `.rbxl` โลคอลเสมอ** — ให้เจ้าของเป็นคนซิงก์จาก `main` เข้าห้อง Team Create หลักหลัง merge แล้วเท่านั้น
4. **ห้าม `Force Push`** — ถ้างานชนกัน (Conflict) หรือแก้ไฟล์เดียวกัน:
   - ไม่ต้องลบงานใคร ให้ push branch ตัวเองขึ้น PR ไว้ทั้งคู่
   - บอทบน PR จะขึ้นเตือนชื่อไฟล์ที่ชนกันทันที แล้วค่อยเอา PR ทั้งสองมาเทียบ/คุยกันก่อน merge
5. **อัปเดตโค้ดตลอดเวลา**:
   - ก่อนเริ่มงานหรือทำต่อทุกวัน ให้ Claude ดึง `origin/main` ล่าสุดเข้าเครื่องก่อนเสมอ
   - ระหว่างทำ (และทุกครั้งก่อนปิดคอม) ให้ Claude ช่วย `commit + push` ขึ้น branch ตัวเองเก็บไว้เสมอ เพื่อให้อีกฝ่ายเห็นโค้ดล่าสุดและทำต่อได้ 24 ชม. พรุ่งนี้เปิดเครื่องมาก็ทำต่อบน branch เดิมได้ทันที
6. **ปิดไฟล์ `.rbxl` ที่ build จาก rojo (`build/*.rbxl`, `local-test.rbxl`) ให้กด `Don't Save` เสมอ**:
   - โค้ดจริงอยู่ใน Git ถ้ากด Save จะเอาของเก่าในเซสชันไปทับไฟล์ที่เพิ่ง build ใหม่ แล้วรอบหน้าจะได้เทสโค้ดเก่า
   - **ยกเว้น** ถ้าสร้างของเองใน Studio (คอร์ต, โมเดล, UI) แล้วอยากเก็บไว้: ก่อนปิดให้คลิกขวาที่ของนั้น → `Save to File` (`.rbxm`) แล้วเอาเข้า repo หรือไปทำใน Team Create (เซฟขึ้นคลาวด์เอง) ไม่งั้นกด Don't Save แล้วของหายหมด
   - AI ที่บอกให้ปิด/เปิดไฟล์ Studio ใหม่ต้องเตือนเรื่องนี้ทุกครั้ง
