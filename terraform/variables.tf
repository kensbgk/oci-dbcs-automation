variable "tenancy_ocid"          { type = string }
variable "user_ocid"             { type = string }
variable "fingerprint"           { type = string }
variable "private_key_path"      { type = string }
variable "region"                { type = string default = "us-ashburn-1" }
variable "compartment_ocid"      { type = string }
variable "subnet_ocid"           { type = string }
variable "ssh_public_key_path"   { type = string default = "~/.ssh/oci_key.pub" }
variable "admin_password"        { type = string sensitive = true }

variable "display_name"          { type = string default = "dbadev01" }
variable "hostname"              { type = string default = "dbadev01" }
variable "shape"                 { type = string default = "VM.Standard.E4.Flex" }
variable "cpu_core_count"        { type = number default = 1 }

variable "db_name"               { type = string default = "DEV01" }
variable "pdb_name"              { type = string default = "pdb01" }

# CHANGED FROM v1 (was 21.15.0.0):
variable "db_version"            { type = string default = "19.27.0.0" }
variable "storage_gbs"           { type = number default = 256 }
variable "storage_management"    { type = string default = "ASM" }  # CHANGED from LVM
