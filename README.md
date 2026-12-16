
Huawei MateBook D16 (2024) - Hackintosh EFI

Folders and config.plist file to boot macOS Tahoe 26.7.3 - 26.7.4 on the Huawei MateBook D16 (2024) (Intel Core i5-12450H, 16GB RAM), including all necessary patches for a fully working setup.

💻 Hardware & BIOS Info

• Laptop: Huawei MateBook D16 (2024)
• CPU: Intel Core i5-12450H
• RAM: 16GB
• BIOS Version Tested: 1.13
• BIOS Settings: Only disable Secure Boot (keep everything else at default).

✅ What Works

• GPU (Graphics acceleration)
• Sleep / Wake
• Trackpad
• Audio
• Wi-Fi & Bluetooth
• Everything else works out of the box.

❌ What Doesn't Work

• Fingerprint Reader

🛠️ Installation & Setup Instructions

1. Copy these folders into your EFI partition.
2. Open the included config.plist with GenSMBIOS and generate your own unique serial numbers (SystemSerialNumber, MLB, SystemUUID, and ROM).
3. Save the file and reboot.
You are now ready to perform a fresh installation or, if you already have macOS Tahoe installed, get all hardware features working properly.
