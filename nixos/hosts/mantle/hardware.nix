{ ... }:
{
  # LG Gram 15ZD990: Intel i5-8265U (Whiskey Lake), 23GB RAM.
  # Wi-Fi(Intel CNVi)와 USB-C Ethernet(RTL8153)을 함께 쓴다. Wi-Fi/이더넷 펌웨어를
  # 위해 redistributable firmware가 필요하고, kexec 초기 네트워크를 위해 USB NIC
  # 드라이버를 initrd에도 넣는다.
  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "ahci"
    "usb_storage"
    "sd_mod"
    "usbnet"
    "r8152"
    "cdc_ncm"
  ];

  boot.kernelModules = [
    "kvm-intel"
    "iwlwifi"
    "r8152"
  ];

  hardware.cpu.intel.updateMicrocode = true;
  hardware.enableRedistributableFirmware = true;
}
