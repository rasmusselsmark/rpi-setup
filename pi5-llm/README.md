# Raspberry Pi 5 Local LLM Setup (`llama.cpp`)

Idempotent setup script for a **Raspberry Pi 5 (16GB RAM)** with an NVMe SSD HAT. It clones Raspberry Pi OS from the SD card to the NVMe drive, compiles `llama.cpp`, downloads text-only GGUF models to `/opt/llm-models`, and configures `llama-server` as a systemd router service on port `8080`.

## Prerequisites

Use [Raspberry Pi Imager](https://www.raspberrypi.com/software/) to prepare SD card with Raspberry Pi OS, and boot your Raspberry Pi.

## Setup

Run as your normal user (**do not** run with `sudo`):

Clones the SD card to the NVMe SSD, shuts down, and automatically finishes installing `llama.cpp` and downloading models on the first SSD boot:

```bash
curl -fsSL https://raw.githubusercontent.com/rasmusselsmark/rpi-setup/main/pi5-llm/setup.sh | bash -s -- --auto-resume
```

1. Wait for the Pi to shut down, then remove the microSD card and power it back on.
1. Monitor the background build and model downloads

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
