{ ... }:
{
  # LG Gram 15ZD990: Intel i5-8265U (Whiskey Lake), 23GB RAM, Wi-Fi only.
  # 루트는 WD Blue SN570 1TB의 p5. Wi-Fi 펌웨어를 위해 redistributable firmware 필요.
  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "ahci"
    "usb_storage"
    "sd_mod"
  ];

  boot.kernelModules = [
    "kvm-intel"
    "iwlwifi"
  ];

  hardware.cpu.intel.updateMicrocode = true;
  hardware.enableRedistributableFirmware = true;
}
