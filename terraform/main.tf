############################################
# Existing Azure Resource Group
############################################

data "azurerm_resource_group" "rg" {
  name = var.resource_group_name
}

############################################
# Virtual Network
############################################

resource "azurerm_virtual_network" "vnet" {
  name                = var.vnet_name
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name

  address_space = var.vnet_address_space

  tags = var.tags
}

############################################
# Subnet
############################################

resource "azurerm_subnet" "subnet" {
  name                 = var.subnet_name
  resource_group_name  = data.azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name

  address_prefixes = var.subnet_address_prefixes
}

############################################
# Network Security Group
############################################

resource "azurerm_network_security_group" "nsg" {
  name                = var.nsg_name
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name

  security_rule {
    name                       = "AllowSSHFromApprovedIP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.admin_ip_cidr
    destination_address_prefix = "*"
  }

  tags = var.tags
}

############################################
# Standard Public IP
############################################

resource "azurerm_public_ip" "pip" {
  name                = "ecosort-public-ip"
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name

  allocation_method = "Static"
  sku               = "Standard"

  tags = var.tags
}

############################################
# Network Interface
############################################

resource "azurerm_network_interface" "nic" {
  name                = "ecosort-nic"
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.pip.id
  }

  tags = var.tags
}

############################################
# NSG Association
############################################

resource "azurerm_network_interface_security_group_association" "association" {
  network_interface_id      = azurerm_network_interface.nic.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

############################################
# Ubuntu Linux Virtual Machine
############################################

resource "azurerm_linux_virtual_machine" "webvm" {
  name                = var.vm_name
  location            = data.azurerm_resource_group.rg.location
  resource_group_name = data.azurerm_resource_group.rg.name

  size           = var.vm_size
  admin_username = var.admin_username

  disable_password_authentication = true

  network_interface_ids = [
    azurerm_network_interface.nic.id
  ]

  ##########################################
  # SSH Public Key
  ##########################################

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(var.ssh_public_key_path)
  }

  ##########################################
  # Managed OS Disk
  ##########################################

  os_disk {
    name                 = "ecosort-osdisk"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  ##########################################
  # Ubuntu 22.04 Image
  ##########################################

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  ##########################################
  # Trainer-Provided Runtime Identity
  ##########################################

  identity {
    type = "UserAssigned"

    identity_ids = [
      var.runtime_identity_id
    ]
  }

  ##########################################
  # Boot Diagnostics
  ##########################################

  boot_diagnostics {}

  ##########################################
  # Resource Tags
  ##########################################

  tags = var.tags

  depends_on = [
    azurerm_network_interface_security_group_association.association
  ]
}