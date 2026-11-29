# 🛟 Android Partition Backup – sao lưu IMEI, EFS, persist trước khi quá muộn

Script **chỉ đọc** giúp sao lưu những phân vùng **riêng của từng máy** (IMEI / EFS, hiệu chuẩn cảm biến, Wi‑Fi, bảng phân vùng GPT, bootloader…) **trước khi** bạn chạy bất kỳ script root nào.

> [!WARNING]
> Gần đây rất nhiều người dùng **root tạm thời** bị lừa chạy script `.sh` "tối ưu / mở khoá tính năng". Script đó ghi đè lên phân vùng bootloader, EFS hoặc cả bảng phân vùng, khiến máy **không vào được fastboot**, mất IMEI, và phải **thay chip UFS ("đục ổ cứng")**.
> Dữ liệu EFS / persist là **duy nhất cho từng máy**, không tải lại ở đâu được. **Chưa có bản sao lưu thì có thay chip cũng không lấy lại được IMEI gốc.**

## ✨ Tính năng

- **Chỉ đọc**: script không bao giờ ghi vào phân vùng (chỉ có `dd if=<phân vùng> of=<file trong thư mục sao lưu>`).
- **Hai chế độ**:
  - Mặc định: chỉ các phân vùng **không thể lấy lại** (EFS, persist, NV, devinfo, secdata, keystore, frp…).
  - `--full`: thêm toàn bộ chuỗi khởi động và firmware (xbl, abl, tz, modem, boot, vendor_boot…, cả slot a/b).
- **Bảng phân vùng GPT** của từng ổ (đầu và cuối ổ). Thợ có thể dùng nó để dựng lại bảng phân vùng bị xoá.
- **Bản đồ phân vùng** (`partitions.txt`): tên, thiết bị, kích thước.
- **Kiểm tra SHA‑256** từng file với phân vùng thật, kèm file `SHA256SUMS`.
- Báo lỗi rõ ràng khi bị SELinux chặn đọc hoặc khi thiếu dung lượng.
- `RESTORE_NOTES.txt` hướng dẫn khôi phục an toàn, kèm thông tin máy (`info.txt`).

## 📱 Hỗ trợ

| Nền tảng | Phân vùng quan trọng được sao lưu ở chế độ mặc định |
|---|---|
| **Qualcomm** (Snapdragon) | `modemst1`, `modemst2`, `fsg`, `fsc` (EFS / IMEI), `persist`, `persistbak`, `devinfo`, `ssd`, `secdata`, `keystore`, `frp`, `cdt` |
| **MediaTek** (Dimensity / Helio) | `nvram`, `nvdata`, `nvcfg`, `protect1/2` (`protect_f/s`), `proinfo`, `seccfg`, `persist` |
| **Samsung / Google Tensor** | `efs`, `sec_efs`, `cpefs`, `efs_backup`, `efs_factory`, `modem_userdata`, `persist` |
| **Unisoc** | `prodnv`, `miscdata`, `l_fixnv1/2`, `l_runtimenv1/2`, `wcnfixnv1`, `wcnruntimenv1` |

Phân vùng nào máy không có thì script tự bỏ qua. Script đã được viết cho các máy Qualcomm (như Lenovo TB322FC); với các nền tảng khác tên phân vùng lấy theo quy ước phổ biến. **Hãy mở `partitions.txt` và `backup.log` để chắc chắn máy bạn đã được sao lưu đủ.** Nếu máy dùng tên khác, hãy chạy `--full` hoặc mở issue.

**Yêu cầu:**
- Có quyền root: Magisk, KernelSU / BakaSU / SukiSU, APatch, hoặc root tạm thời.
- Máy có thư mục `/dev/block/by-name` (gần như mọi máy Android 7 trở lên).

**Giới hạn:**
- Một số công cụ root tạm thời cho uid 0 nhưng **context SELinux bị giới hạn**, nên không đọc được block device. Khi đó script báo `FAIL … cannot read` (xem phần Câu hỏi thường gặp).
- Máy Samsung: root sẽ làm Knox chuyển trạng thái, việc đó không liên quan tới script này.

## 🚀 Cách dùng

1. Tải [`backup_partitions_ext.sh`](backup_partitions_ext.sh) vào thư mục `Download` của máy.
2. Mở `adb shell` hoặc Termux, rồi chạy bằng root:

```sh
# Chỉ dữ liệu riêng của máy (khuyên dùng, vài chục đến vài trăm MB)
su -c sh /sdcard/Download/backup_partitions_ext.sh

# Đầy đủ: thêm bootloader / firmware, đóng gói thành 1 file .tar
su -c sh /sdcard/Download/backup_partitions_ext.sh --full --tar
```

| Tuỳ chọn | Ý nghĩa |
|---|---|
| `--full` | Sao lưu mọi phân vùng trừ `userdata`, `super`, `metadata`, `cache` |
| `--max-size MB` | Giới hạn kích thước mỗi phân vùng ở chế độ `--full` (mặc định 512) |
| `--out DIR` | Thư mục lưu (mặc định `/sdcard/Download`) |
| `--tar` | Đóng gói kết quả thành một file `.tar` |

Kết quả nằm trong `/sdcard/Download/partition_backup_<model>_<ngày giờ>/`:

```
info.txt            model, ROM, bản vá bảo mật, kernel, slot
partitions.txt      bản đồ phân vùng
gpt/                bảng phân vùng GPT của từng ổ (sda_head.bin, sda_tail.bin…)
*.img               ảnh phân vùng
SHA256SUMS          mã kiểm tra
backup.log          nhật ký
RESTORE_NOTES.txt   ghi chú khôi phục
```

### ⚠️ Sau khi chạy xong

1. **Chép cả thư mục (hoặc file `.tar`) sang máy tính, ổ cứng ngoài hoặc lưu trữ đám mây.** Bản sao lưu nằm trong máy sẽ mất cùng với máy.
2. Trên máy tính, kiểm tra lại: `sha256sum -c SHA256SUMS`, mọi dòng phải là `OK`.
3. **Không chia sẻ các file này cho bất kỳ ai.** Chúng chứa IMEI, địa chỉ MAC, dữ liệu hiệu chuẩn và FRP của máy bạn.
4. Sao lưu lại sau mỗi lần cập nhật firmware lớn, nhất là khi dùng `--full`.

## 🔧 Khi gặp sự cố: dùng bản sao lưu thế nào?

> [!CAUTION]
> **Chỉ khôi phục đúng phần bị hỏng, và chỉ khôi phục lên chính máy đã sao lưu.**
> Luôn kiểm tra bằng `sha256sum -c SHA256SUMS` trước. Ảnh bootloader (`xbl`, `abl`, `tz`…) phải **khớp phiên bản firmware đang cài**. Ghi ảnh cũ đè lên firmware mới hơn có thể làm **brick cứng**.

### 1. Máy vẫn khởi động được, còn root

Đây là trường hợp thường gặp nhất: mất IMEI hoặc mất sóng, hoặc cảm biến và Wi‑Fi không hoạt động.

```sh
cd /sdcard/Download/partition_backup_<...>
sha256sum -c SHA256SUMS

# Mất IMEI / sóng (Qualcomm): khôi phục EFS
for p in modemst1 modemst2 fsg fsc; do
  [ -f $p.img ] && dd if=$p.img of=/dev/block/by-name/$p
done

# Cảm biến / Wi-Fi lỗi: khôi phục persist
dd if=persist.img of=/dev/block/by-name/persist

sync; reboot
```

- MediaTek: thay danh sách bằng `nvram nvdata nvcfg protect1 protect2`. Samsung: `efs sec_efs`.
- Nếu kernel có **Baseband-guard**, lệnh ghi sẽ bị chặn (đó là chủ đích của nó). Hãy khôi phục trong recovery, hoặc tạm dùng kernel không có Baseband-guard.

### 2. Máy không khởi động nhưng vẫn vào được fastboot

1. Flash lại **firmware gốc** của hãng để máy khởi động được.
2. Root lại, rồi làm như **mục 1** để khôi phục EFS / persist.

Có thể flash trực tiếp bằng `fastboot flash modemst1 modemst1.img`…, nhưng nhiều máy chặn ghi các phân vùng này qua fastboot. Có máy cần mở khoá thêm (`fastboot flashing unlock_critical`). Vì vậy cách 1 rồi 2 ở trên an toàn và phổ biến hơn.

### 3. Hard brick: không vào được fastboot, máy chỉ hiện chế độ nạp khẩn cấp

Qualcomm hiện **QDLoader 9008 (EDL)**, MediaTek hiện **BROM / Preloader**.

- Trường hợp này cần công cụ nạp ở mức thấp: Qualcomm dùng QFIL hoặc [`bkerler/edl`](https://github.com/bkerler/edl), MediaTek dùng SP Flash Tool hoặc [`mtkclient`](https://github.com/bkerler/mtkclient). Ngoài ra thường cần **firehose / DA có chữ ký và tài khoản uỷ quyền của hãng**. Máy đời mới phần lớn rơi vào trường hợp này, nên thường phải nhờ **trung tâm bảo hành hoặc thợ có tài khoản**.
- **Hãy đưa nguyên thư mục sao lưu cho thợ:**
  - `gpt/` và `partitions.txt` để dựng lại bảng phân vùng bị xoá. `sda` ứng với LUN 0, `sdb` ứng với LUN 1… File `*_head.bin` ghi vào đầu LUN, `*_tail.bin` ghi vào 16 sector 4 KiB cuối LUN.
  - Ảnh bootloader trong bản `--full` để nạp lại chuỗi khởi động khớp với máy.
  - Ảnh EFS / persist / NV để lấy lại IMEI và hiệu chuẩn gốc.

### 4. Phải thay chip UFS / eMMC

Chip mới hoàn toàn trống. Thợ nạp firmware gốc cho chip mới, rồi dùng **EFS / persist / NV từ bản sao lưu** để máy có lại **IMEI gốc** và dữ liệu hiệu chuẩn. **Không có bản sao lưu thì không lấy lại được IMEI gốc.**

## ❓ Câu hỏi thường gặp

**Script có an toàn không? Có ghi gì vào máy không?**
Không. Bạn có thể tự kiểm tra: mọi lệnh `dd` trong script đều có dạng `if=<phân vùng>` (đọc) và `of=<file trong thư mục sao lưu>` (ghi ra file). Không có lệnh nào ghi vào `/dev/block`.

**Báo `FAIL … cannot read (blocked by SELinux / permissions?)`?**
Công cụ root của bạn chưa có quyền đọc block device. Với Magisk hoặc KernelSU, hãy chạy đúng bằng `su -c`. Với root tạm thời, hãy thử bật chế độ SELinux permissive hoặc "full root" trong công cụ (nếu có).

**Cần bao nhiêu dung lượng?**
Chế độ mặc định thường cần vài chục đến vài trăm MB. `--full` thường cần 1 đến 3 GB, tuỳ máy.

**Bao lâu nên sao lưu lại một lần?**
EFS và persist hầu như không đổi, nên sao lưu **một lần** là đủ. Bản `--full` nên làm lại sau mỗi lần cập nhật firmware.

**Máy A/B có cần sao lưu cả hai slot?**
Ở chế độ `--full`, script sao lưu cả `_a` và `_b`. EFS và persist không chia slot.

## 🛡️ Phòng tránh vẫn hơn

- **Không chạy script `.sh` của người lạ bằng root.** Trước khi chạy, mở file ra đọc và cảnh giác với `dd … of=/dev/block`, `blkdiscard`, `mkfs`, các chuỗi base64 khó hiểu, và lệnh tải code về rồi chạy ngay (`curl … | sh`).
- Cẩn thận khi bị hối thúc "chạy ngay", hoặc khi ai đó đòi **điều khiển máy từ xa**.
- Root tạm thời dựa vào lỗ hổng kernel và chạy trên kernel gốc, không có lớp bảo vệ nào. Nếu có thể, hãy mở khoá bootloader và dùng root "chính quy", kết hợp kernel có [**Baseband-guard**](https://github.com/vc-teahouse/Baseband-guard) để chặn ghi vào phân vùng quan trọng.

## 📄 Giấy phép

MIT. Script được cung cấp "nguyên trạng", không có bảo hành. Bạn tự chịu trách nhiệm khi khôi phục phân vùng.
