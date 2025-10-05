# Azure n8n Server Module
# This module creates all resources needed for a single n8n server deployment on Azure

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
  }
}

# Resource Group
resource "azurerm_resource_group" "n8n" {
  name     = "${var.name_prefix}-rg"
  location = var.azure_region

  tags = var.tags
}

# Virtual Network
resource "azurerm_virtual_network" "n8n" {
  name                = "${var.name_prefix}-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.n8n.location
  resource_group_name = azurerm_resource_group.n8n.name

  tags = var.tags
}

# Subnet
resource "azurerm_subnet" "n8n" {
  name                 = "${var.name_prefix}-subnet"
  resource_group_name  = azurerm_resource_group.n8n.name
  virtual_network_name = azurerm_virtual_network.n8n.name
  address_prefixes     = ["10.0.1.0/24"]
}

# Network Security Group
resource "azurerm_network_security_group" "n8n" {
  name                = "${var.name_prefix}-nsg"
  location            = azurerm_resource_group.n8n.location
  resource_group_name = azurerm_resource_group.n8n.name

  security_rule {
    name                       = "SSH"
    priority                   = 1001
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.ssh_cidr
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "HTTP"
    priority                   = 1002
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "HTTPS"
    priority                   = 1003
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  tags = var.tags
}

# Public IP
resource "azurerm_public_ip" "n8n" {
  name                = "${var.name_prefix}-pip"
  resource_group_name = azurerm_resource_group.n8n.name
  location            = azurerm_resource_group.n8n.location
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = var.tags
}

# Network Interface
resource "azurerm_network_interface" "n8n" {
  name                = "${var.name_prefix}-nic"
  location            = azurerm_resource_group.n8n.location
  resource_group_name = azurerm_resource_group.n8n.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.n8n.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.n8n.id
  }

  tags = var.tags
}

# Associate Network Security Group to Network Interface
resource "azurerm_network_interface_security_group_association" "n8n" {
  network_interface_id      = azurerm_network_interface.n8n.id
  network_security_group_id = azurerm_network_security_group.n8n.id
}

# SSH Key
resource "azurerm_ssh_public_key" "n8n" {
  name                = var.key_pair_name
  resource_group_name = azurerm_resource_group.n8n.name
  location            = azurerm_resource_group.n8n.location
  public_key          = file("${path.root}/${var.key_pair_name}.pub")

  tags = var.tags
}

# Virtual Machine
resource "azurerm_linux_virtual_machine" "n8n" {
  name                = var.instance_name
  resource_group_name = azurerm_resource_group.n8n.name
  location            = azurerm_resource_group.n8n.location
  size                = var.vm_size
  admin_username      = "azureuser"

  disable_password_authentication = true

  network_interface_ids = [
    azurerm_network_interface.n8n.id,
  ]

  admin_ssh_key {
    username   = "azureuser"
    public_key = azurerm_ssh_public_key.n8n.public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-focal"
    sku       = "20_04-lts-gen2"
    version   = "latest"
  }

  custom_data = base64encode(templatefile("${path.module}/user-data.sh", {
    domain_name       = var.domain_name
    subdomain         = var.subdomain
    letsencrypt_email = var.letsencrypt_email
    azure_region      = var.azure_region
  }))

  tags = var.tags
}

# Managed Disk for persistent data
resource "azurerm_managed_disk" "n8n_data" {
  name                 = "${var.name_prefix}-data-disk"
  location             = azurerm_resource_group.n8n.location
  resource_group_name  = azurerm_resource_group.n8n.name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.data_disk_size

  tags = var.tags
}

# Attach data disk to VM
resource "azurerm_virtual_machine_data_disk_attachment" "n8n_data" {
  managed_disk_id    = azurerm_managed_disk.n8n_data.id
  virtual_machine_id = azurerm_linux_virtual_machine.n8n.id
  lun                = "10"
  caching            = "ReadWrite"
}