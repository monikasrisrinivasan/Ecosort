############################################
# Azure Storage Account
############################################

resource "azurerm_storage_account" "ecosort_storage" {

  name = var.storage_account_name

  resource_group_name = data.azurerm_resource_group.rg.name

  location = data.azurerm_resource_group.rg.location

  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"

  https_traffic_only_enabled = true

  min_tls_version = "TLS1_2"

  allow_nested_items_to_be_public = false

  shared_access_key_enabled = false

  blob_properties {
    versioning_enabled = true
  }

  tags = var.tags
}

############################################
# Private Blob Container
############################################

resource "azurerm_storage_container" "ecosort_releases" {

  name = var.storage_container_name

  storage_account_id = azurerm_storage_account.ecosort_storage.id

  container_access_type = "private"
}