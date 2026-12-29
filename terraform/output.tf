############################################
# Existing Resource Outputs
############################################

output "resource_group_name" {
  value = data.azurerm_resource_group.rg.name
}

output "vm_name" {
  value = azurerm_linux_virtual_machine.webvm.name
}

output "vm_id" {
  value = azurerm_linux_virtual_machine.webvm.id
}

output "public_ip" {
  value = azurerm_public_ip.pip.ip_address
}

output "private_ip" {
  value = azurerm_network_interface.nic.private_ip_address
}

output "vnet_name" {
  value = azurerm_virtual_network.vnet.name
}

output "subnet_name" {
  value = azurerm_subnet.subnet.name
}

output "ssh_command" {
  value = "ssh -i /root/.ssh/ecosort-key ${var.admin_username}@${azurerm_public_ip.pip.ip_address}"
}

############################################
# Azure Storage Outputs
############################################

output "storage_account_name" {
  description = "EcoSort Azure Storage Account name"
  value       = azurerm_storage_account.ecosort_storage.name
}

output "storage_account_id" {
  description = "EcoSort Azure Storage Account resource ID"
  value       = azurerm_storage_account.ecosort_storage.id
}

output "storage_container_name" {
  description = "EcoSort release container name"
  value       = azurerm_storage_container.ecosort_releases.name
}

output "storage_primary_blob_endpoint" {
  description = "Azure Blob Storage endpoint"
  value       = azurerm_storage_account.ecosort_storage.primary_blob_endpoint
}