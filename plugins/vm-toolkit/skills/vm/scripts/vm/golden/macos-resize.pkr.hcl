# Grows the macOS base's disk (references/vm-setup-macos.md, "A bigger disk"): clones the tart VM `source` into `target`
# with a `disk_gb` disk. The recovery partition moves to the end of the disk (it sits right after the main APFS
# container, which then can't grow, and SIP blocks deleting it from the guest; macOS updates need it), then the main
# container takes the space. Needs Packer and its tart plugin (packer init), and TART_HOME set:
#   TART_HOME=<VM root>/macos/tart packer init macos-resize.pkr.hcl
#   TART_HOME=<VM root>/macos/tart packer build -var key=<VM root>/macos/id_ed25519 macos-resize.pkr.hcl
packer {
  required_plugins {
    tart = {
      version = ">= 1.12.0"
      source  = "github.com/cirruslabs/tart"
    }
  }
}

variable "source" {
  type    = string
  default = "base"
}

variable "target" {
  type    = string
  default = "base-next"
}

variable "disk_gb" {
  type    = number
  default = 100
}

# The VM toolkit's SSH key for macOS guests: <VM root>/macos/id_ed25519
variable "key" {
  type = string
}

source "tart-cli" "base" {
  vm_base_name         = var.source
  vm_name              = var.target
  disk_size_gb         = var.disk_gb
  recovery_partition   = "relocate"
  headless             = true
  ssh_username         = "admin"
  ssh_private_key_file = var.key
  ssh_timeout          = "300s"
}

build {
  sources = ["source.tart-cli.base"]

  # In the guest the system disk is disk0 (disk1 is the virtio-fs share).
  provisioner "shell" {
    inline = [
      "yes | sudo diskutil repairDisk disk0 || true",
      "sudo diskutil apfs resizeContainer disk0s2 0 || true",
      "diskutil list physical",
      "df -h /",
    ]
  }
}
