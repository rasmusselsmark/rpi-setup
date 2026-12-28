#!/usr/bin/env bash
set -euo pipefail

# Replace <your-user> and <your-repo> with your GitHub username and repo name
GH_RAW_HOST="raw.githubusercontent.com"
GH_USER="rasmusselsmark"
GH_REPO="rpi-setup"
REPO_RAW_URL="https://${GH_RAW_HOST}/${GH_USER}/${GH_REPO}/main/pi5-llm/setup.sh"

# 1. Root-user guard (so $USER and $HOME resolve to your regular account)
if [[ "$EUID" -eq 0 ]]; then
  echo "ERROR: Please run this script as your normal user (not with sudo):"
  echo "  $0 ${*}"
  exit 1
fi

AUTO_RESUME=false
for arg in "$@"; do
  case "$arg" in
    --auto-resume) AUTO_RESUME=true ;;
    *)
      echo "Unknown option: $arg"
      echo "Usage: $0 [--auto-resume]"
      exit 1
      ;;
  esac
done

# 2. Ensure a persistent executable copy exists at ~/setup.sh (even when run via `curl | bash`)
SCRIPT_PATH="$HOME/setup.sh"
if [[ -f "$0" && "$(realpath "$0")" != "$SCRIPT_PATH" ]]; then
  cp "$(realpath "$0")" "$SCRIPT_PATH"
  chmod +x "$SCRIPT_PATH"
elif [[ ! -f "$0" ]]; then
  curl -fsSL "$REPO_RAW_URL" -o "$SCRIPT_PATH"
  chmod +x "$SCRIPT_PATH"
fi

ROOT_DEV=$(findmnt -n -o SOURCE /)

# ==========================================
# PART 1: Clone SD Card to NVMe SSD (only if booted from SD card)
# ==========================================
if [[ "$ROOT_DEV" == /dev/mmcblk* ]]; then
  echo "==> Booted from SD card ($ROOT_DEV). Cloning OS to NVMe SSD..."

  if [[ ! -b /dev/nvme0n1 ]]; then
    echo "ERROR: /dev/nvme0n1 not found. Check your NVMe HAT connection."
    exit 1
  fi

  if ! command -v rpi-clone &>/dev/null; then
    RPI_CLONE_URL="https://${GH_RAW_HOST}/geerlingguy/rpi-clone/master/install"
    curl -fsSL "$RPI_CLONE_URL" | sudo bash
  fi

  sudo rpi-eeprom-update -a
  sudo rpi-clone nvme0n1 -U

  # Optional: Install a one-shot systemd unit onto the cloned SSD so Part 2 runs automatically on first boot
  if [[ "$AUTO_RESUME" == true ]]; then
    echo "==> Configuring auto-resume service on cloned SSD..."
    SSD_MNT=$(mktemp -d)
    sudo mount /dev/nvme0n1p2 "$SSD_MNT"

    sudo tee "$SSD_MNT/etc/systemd/system/pi5-llm-resume.service" >/dev/null <<EOF
[Unit]
Description=Resume Pi 5 LLM Setup (Part 2) on First SSD Boot
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=$USER
WorkingDirectory=$HOME
ExecStart=/usr/bin/env bash -lc '$SCRIPT_PATH >> $HOME/setup-part2.log 2>&1'
ExecStartPost=/usr/bin/sudo /bin/systemctl disable pi5-llm-resume.service
ExecStartPost=/usr/bin/sudo /bin/rm -f /etc/systemd/system/pi5-llm-resume.service

[Install]
WantedBy=multi-user.target
EOF

    sudo mkdir -p "$SSD_MNT/etc/systemd/system/multi-user.target.wants"
    sudo ln -sf /etc/systemd/system/pi5-llm-resume.service \
      "$SSD_MNT/etc/systemd/system/multi-user.target.wants/pi5-llm-resume.service"

    sudo umount "$SSD_MNT"
    rmdir "$SSD_MNT"
    echo "==> Auto-resume enabled. Part 2 will run automatically after reboot (log: ~/setup-part2.log)."
  fi

  echo "==> Clone complete. Shutting down now..."
  echo "==> Remove the SD card and power the Raspberry Pi 5 back on."
  sudo shutdown now
  exit 0
fi

echo "==> Booted from SSD ($ROOT_DEV). Running Part 2..."

# ==========================================
# PART 2: Update OS, Build/Update llama.cpp, & Serve Models
# ==========================================
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y build-essential cmake git libcurl4-openssl-dev

GH_HOST="github.com"
LLAMA_ORG="ggml-org"
LLAMA_NAME="llama.cpp"
REPO_DIR="$HOME/src/${GH_HOST}/${LLAMA_ORG}/${LLAMA_NAME}"
LLAMA_CLONE_URL="https://${GH_HOST}/${LLAMA_ORG}/${LLAMA_NAME}.git"

mkdir -p "$(dirname "$REPO_DIR")"

if [[ -d "$REPO_DIR/.git" ]]; then
  echo "==> Updating existing llama.cpp repository..."
  git -C "$REPO_DIR" pull --ff-only
else
  echo "==> Cloning llama.cpp repository..."
  git clone "$LLAMA_CLONE_URL" "$REPO_DIR"
fi

# Stop running service before overwriting /usr/local/bin/llama-server
if systemctl is-active --quiet llama-server; then
  sudo systemctl stop llama-server
fi

cmake -S "$REPO_DIR" -B "$REPO_DIR/build" -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=ON -DGGML_NATIVE=ON
cmake --build "$REPO_DIR/build" --config Release -j4
sudo cmake --install "$REPO_DIR/build" --prefix /usr/local
sudo ldconfig

# Create dedicated model storage folder
sudo mkdir -p /opt/llm-models
sudo chown -R "$USER:$USER" /opt/llm-models

# Clean up any legacy symlinks from earlier runs so models aren't listed twice
rm -rf /opt/llm-models/Qwen2.5-Coder-7B-Instruct-GGUF /opt/llm-models/*.gguf

grep -qxF 'export LLAMA_CACHE=/opt/llm-models' ~/.bashrc || echo 'export LLAMA_CACHE=/opt/llm-models' >> ~/.bashrc
export LLAMA_CACHE=/opt/llm-models

# Download text-only GGUF models (llama download skips files already in cache)
llama download -hf Qwen/Qwen2.5-Coder-7B-Instruct-GGUF:Q4_K_M --no-mmproj
llama download -hf xtools-at/Qwensploit-V2-9B-CyberSecurity-Qwen3.5-GGUF:Q4_K_M --no-mmproj

# Write systemd router service (auto-discovers all models cached in LLAMA_CACHE)
sudo tee /etc/systemd/system/llama-server.service >/dev/null <<EOF
[Unit]
Description=llama.cpp Router Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$USER
Environment="LLAMA_CACHE=/opt/llm-models"
ExecStart=/usr/local/bin/llama-server \\
  --models-max 1 \\
  --host 0.0.0.0 \\
  --port 8080 \\
  -c 8192 \\
  -t 4
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now llama-server
sudo systemctl restart llama-server
sudo systemctl status llama-server --no-pager
