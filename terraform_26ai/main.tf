terraform {
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 5.0"
    }
  }
}

provider "oci" {
  tenancy_ocid     = var.tenancy_ocid
  user_ocid        = var.user_ocid
  fingerprint      = var.fingerprint
  private_key_path = var.private_key_path
  region           = var.region
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.compartment_ocid
}

resource "oci_database_db_system" "dbadev01" {
  compartment_id                  = var.compartment_ocid
  availability_domain             = data.oci_identity_availability_domains.ads.availability_domains[0].name
  subnet_id                       = var.subnet_ocid
  shape                           = var.shape
  cpu_core_count                  = var.cpu_core_count
  database_edition                = "ENTERPRISE_EDITION"
  license_model                   = "LICENSE_INCLUDED"
  hostname                        = var.hostname
  display_name                    = var.display_name
  node_count                      = 1
  data_storage_size_in_gb         = var.storage_gbs
  storage_volume_performance_mode = "BALANCED"

  # ADDED: make ASM explicit (recreate-cycle determinism)
  db_system_options {
    storage_management = var.storage_management
  }

  ssh_public_keys = [file(var.ssh_public_key_path)]

  db_home {
    db_version = var.db_version
    database {
      admin_password = var.admin_password
      db_name        = var.db_name
      pdb_name       = var.pdb_name
      character_set  = "AL32UTF8"
      ncharacter_set = "AL16UTF16"
      db_workload    = "OLTP"
    }
  }
}

output "db_system_ocid" { value = oci_database_db_system.dbadev01.id }
output "db_system_state" { value = oci_database_db_system.dbadev01.state }

# --- Node/VNIC data sources for real IP addresses ---
data "oci_database_db_nodes" "dbadev01_nodes" {
  compartment_id = var.compartment_ocid
  db_system_id   = oci_database_db_system.dbadev01.id
}

data "oci_core_vnic" "dbadev01_vnic" {
  vnic_id = data.oci_database_db_nodes.dbadev01_nodes.db_nodes[0].vnic_id
}

# --- IP address outputs (fetched from the VNIC, not the DB System resource) ---
output "public_ip" { value = data.oci_core_vnic.dbadev01_vnic.public_ip_address }
output "private_ip" { value = data.oci_core_vnic.dbadev01_vnic.private_ip_address }
output "hostname" { value = oci_database_db_system.dbadev01.hostname }
