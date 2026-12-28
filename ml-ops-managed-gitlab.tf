# Infrastructure for the Yandex Managed Service for Gitlab and Yandex Compute Cloud Virtual Machine
#
# RU: https://yandex.cloud/ru/docs/architecture/mlops-in-managed-gitlab
# EN: https://yandex.cloud/en/docs/architecture/mlops-in-managed-gitlab
#
# Configure the parameters of the Gitlab instance and virtual machine:
locals {
  # The following settings are to be specified by the user. Change them as you wish.

  # Settings for the Managed Service for Gitlab:
  instance_name   = "" # Gitlab instance name
  instance_login  = "" # Gitlab instance administrator login
  instance_email  = "" # Gitlab instance administrator e-mail
  instance_domain = "" # Gitlab instance domain name. Must be in gitlab.yandexcloud.net DNS zone.

  # Settings for the Compute Cloud Virtual Machine:
  vm_username    = "ubuntu" # Default user of the Ubuntu image
  vm_public_key  = "" # Path to public SSH key file

  # Settings for the Service Account:
  sa_folder_id   = "" # ID of the folder for the service account

  # The following settings are predefined. Change them only if necessary.
  network_name          = "net-gitlab"           # Network name
  subnet_name           = "subnet-gitlab-a"      # Subnet name
  zone_a_v4_cidr_blocks = "10.16.0.0/24"         # CIDR block for the subnet in the ru-central1-a availability zone
  sa_name               = "gitlab-sa"            # Name of the service account
  vm_name               = "vm-mlops"             # Compute Cloud Virtual machine name
  vm_image_id           = "fd877ecp8lspqr9a5otj" # Ubuntu 24.04 LTS OSLogin boot disk image ID
}

# Network infrastructure for the Managed Service for Gitlab instance

resource "yandex_vpc_network" "network" {
  description = "Network for the Managed Service for Gitlab instance and Compute Cloud VM"
  name        = local.network_name
}

resource "yandex_vpc_subnet" "subnet-a" {
  description    = "Subnet in the ru-central1-a availability zone"
  name           = local.subnet_name
  zone           = "ru-central1-a"
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = [local.zone_a_v4_cidr_blocks]
}

resource "yandex_vpc_default_security_group" "gitlab-security-group" {
  description = "Security group for the Managed Service for Gitlab instance"
  network_id  = yandex_vpc_network.network.id

  ingress {
    description    = "Allows connecting to VM and working with Git-repository over SSH"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "Allows working with Git-repository over SSH"
    protocol       = "TCP"
    port           = 2222
    v4_cidr_blocks = [local.zone_a_v4_cidr_blocks, "${yandex_compute_instance.vm-ubuntu.network_interface[0].nat_ip_address}/32"]
  }

  ingress {
    description    = "Allows working with Git-repository over HTTPS"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = [local.zone_a_v4_cidr_blocks]
  }

  ingress {
    description    = "Allows using Lets Encrypt certificate for HTTPS"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "Allows using Lets Encrypt certificate for HTTPS"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "Allows incoming connection for instance backup"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["213.180.193.243/32"]
  }

  ingress {
    description       = "Allows incoming traffic for instance health checks by network balancer"
    protocol          = "TCP"
    port              = 80
    predefined_target = "loadbalancer_healthchecks"
  }

  egress {
    description    = "Allows using Lets Encrypt certificate for HTTPS"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Allows outgoing connection for instance backup"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["213.180.193.243/32"]
  }

  egress {
    description    = "Allows access to the metadata service and package repositories over HTTP"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Allows outgoing connection to DNS service"
    protocol       = "UDP"
    port           = 53
    v4_cidr_blocks = ["10.16.0.2/32"]
  }

  egress {
    description    = "Allows outgoing connection to NTP service"
    protocol       = "UDP"
    port           = 123
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Allows SSH access to the GitLab repository and instance workers"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Allows SSH access to the GitLab repository"
    protocol       = "TCP"
    port           = 2222
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_iam_service_account" "sa" {
  name        = local.sa_name
  folder_id   = local.sa_folder_id
}

resource "yandex_resourcemanager_folder_iam_member" "admin-account-compute" {
  folder_id = local.sa_folder_id
  role      = "compute.admin"
  member    = "serviceAccount:${yandex_iam_service_account.sa.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "admin-account-vpc" {
  folder_id = local.sa_folder_id
  role      = "vpc.admin"
  member    = "serviceAccount:${yandex_iam_service_account.sa.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "user-account-iam" {
  folder_id = local.sa_folder_id
  role      = "iam.serviceAccounts.user"
  member    = "serviceAccount:${yandex_iam_service_account.sa.id}"
}

resource "yandex_gitlab_instance" "my_gitlab_instance" {
  name                      = local.instance_name
  resource_preset_id        = "s2.micro" # 2 vCPU, 8 GB RAM
  disk_size                 = 30 # GB
  admin_login               = local.instance_login
  admin_email               = local.instance_email
  domain                    = local.instance_domain
  subnet_id                 = yandex_vpc_subnet.subnet-a.id
  approval_rules_id         = "BASIC"
  backup_retain_period_days = 10
}

resource "yandex_compute_instance" "vm-ubuntu" {
  name         = local.vm_name
  platform_id  = "standard-v3" # Intel ice Lake
  zone         = "ru-central1-a"

  resources {
    cores  = "2"
    memory = "8"
  }

  boot_disk {
    initialize_params {
      image_id = local.vm_image_id
    }
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.subnet-a.id
    nat       = true
  }

  metadata = {
    ssh-keys = "${local.vm_username}:${file(local.vm_public_key)}"
  }
}
