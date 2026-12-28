# Raspberry Pi 5 Local LLM Setup (`llama.cpp`)

Idempotent setup script for a **Raspberry Pi 5 (16GB RAM)** with an NVMe SSD HAT. It clones Raspberry Pi OS from the SD card to the NVMe drive, compiles `llama.cpp`, downloads text-only GGUF models to `/opt/llm-models`, and configures `llama-server` as a systemd router service on port `8080`.

## Prerequisites

Use [Raspberry Pi Imager](https://www.raspberrypi.com/software/) to prepare SD card with Raspberry Pi OS, and boot your Raspberry Pi.

## Setup

Run as your normal user (**do not** run with `sudo`):

1. Clone the SD card to the NVMe SSD. The Pi shuts down when the clone is complete:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/rasmusselsmark/rpi-setup/main/pi5-llm/setup.sh | bash
   ```

1. Remove the microSD card and power the Pi back on. It now boots from the SSD.
1. Log in and run the script again to build `llama.cpp`, download models, and start `llama-server`:

   ```bash
   ~/setup.sh
   ```

## Access the LLM UI

Once the script finishes and llama-server is active:

* Web Chat UI: Open `http://<raspberry-pi-ip>:8080` in any browser on your local network.
* OpenAI-Compatible API: Point local tools (VS Code Continue, Open WebUI, Python scripts) to `http://<raspberry-pi-ip>:8080/v1`

## Useful Service Commands

```bash
sudo systemctl status llama-server   # Check service status
journalctl -u llama-server -f        # View live server logs
sudo systemctl restart llama-server  # Restart after adding new models
```
