# Infrastructure for the Yandex Managed Service for GitLab and Yandex Compute Cloud Virtual Machine
#
# RU: https://yandex.cloud/ru/docs/architecture/mlops-in-managed-gitlab
# EN: https://yandex.cloud/en/docs/architecture/mlops-in-managed-gitlab
#
# Configure the parameters of the GitLab instance and virtual machine:
locals {
  # The following settings are to be specified by the user. Change them as you wish.

  # Settings for the Managed Service for GitLab:
  instance_name   = "" # GitLab instance name
  instance_login  = "" # GitLab instance administrator login
  instance_email  = "" # GitLab instance administrator e-mail
  instance_domain = "" # GitLab instance domain name. Must be in gitlab.yandexcloud.net DNS zone.

  # Network settings:
  zone                      = "ru-central1-a" # Availability zone for the subnet, GitLab instance, and VM
  ssh_source_ip             = ""              # Public IPv4 address of the computer used to connect to the VM
  enable_managed_runner_nat = false           # Set to true to create a billable NAT gateway for managed runner workers

  # Settings for the Compute Cloud virtual machine:
  vm_public_key = "" # Absolute path to the public SSH key file

  # Settings for the service account:
  sa_folder_id = "" # ID of the folder for the service account

  # The following settings are predefined. Change them only if necessary.
  network_name = "net-gitlab"
  subnet_name  = "subnet-gitlab"
  subnet_cidr  = "10.16.0.0/24"
  dns_cidr     = "${cidrhost(local.subnet_cidr, 2)}/32"
  sa_name      = "gitlab-sa"
  vm_name      = "vm-mlops"
  vm_image_id  = "fd877ecp8lspqr9a5otj" # Ubuntu 24.04 LTS OSLogin boot disk image ID
  vm_username  = "ubuntu"               # Default user of the Ubuntu image
}

resource "yandex_vpc_network" "network" {
  name        = local.network_name
  description = "Network for the Managed Service for GitLab instance and Compute Cloud VM"
}

# Managed runner workers need internet access to pull job images.
resource "yandex_vpc_gateway" "runner" {
  count = local.enable_managed_runner_nat ? 1 : 0
  name  = "gitlab-runner-nat"
  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "runner" {
  count      = local.enable_managed_runner_nat ? 1 : 0
  name       = "gitlab-runner-routes"
  network_id = yandex_vpc_network.network.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.runner[0].id
  }
}

# Keep the existing subnet when upgrading an earlier deployment in the same zone.
moved {
  from = yandex_vpc_subnet.subnet-a
  to   = yandex_vpc_subnet.subnet
}

resource "yandex_vpc_subnet" "subnet" {
  description    = "Subnet in the ${local.zone} availability zone"
  name           = local.subnet_name
  zone           = local.zone
  network_id     = yandex_vpc_network.network.id
  v4_cidr_blocks = [local.subnet_cidr]
  route_table_id = local.enable_managed_runner_nat ? yandex_vpc_route_table.runner[0].id : null
}

# Only the user's computer needs SSH access to the development VM.
resource "yandex_vpc_security_group" "vm" {
  name       = "vm-mlops-sg"
  network_id = yandex_vpc_network.network.id

  ingress {
    description    = "SSH from the user's computer"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["${local.ssh_source_ip}/32"]
  }

  dynamic "egress" {
    for_each = {
      22   = "Git over SSH"
      2222 = "Git over SSH"
      80   = "Package repositories"
      443  = "GitLab and package repositories"
    }
    content {
      description    = egress.value
      protocol       = "TCP"
      port           = tonumber(egress.key)
      v4_cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    description    = "Subnet DNS resolver"
    protocol       = "UDP"
    port           = 53
    v4_cidr_blocks = [local.dns_cidr]
  }

  egress {
    description    = "Time synchronization"
    protocol       = "UDP"
    port           = 123
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# The GitLab instance and its managed runner workers use the network's default security group.
resource "yandex_vpc_default_security_group" "gitlab-security-group" {
  description = "Security group for the Managed Service for GitLab instance and workers"
  network_id  = yandex_vpc_network.network.id

  ingress {
    description    = "Git over SSH from the development VM and SSH to workers"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [local.subnet_cidr, "${yandex_compute_instance.vm-ubuntu.network_interface[0].nat_ip_address}/32"]
  }

  ingress {
    description    = "Git over SSH from the development VM"
    protocol       = "TCP"
    port           = 2222
    v4_cidr_blocks = [local.subnet_cidr, "${yandex_compute_instance.vm-ubuntu.network_interface[0].nat_ip_address}/32"]
  }

  ingress {
    description    = "Let's Encrypt validation"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description       = "Load balancer health checks"
    protocol          = "TCP"
    port              = 80
    predefined_target = "loadbalancer_healthchecks"
  }

  ingress {
    description    = "GitLab HTTPS access and instance backups"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "HTTPS for certificates, backups, GitLab and container images"
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Metadata service and package repositories"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Subnet DNS resolver"
    protocol       = "UDP"
    port           = 53
    v4_cidr_blocks = [local.dns_cidr]
  }

  egress {
    description    = "Time synchronization"
    protocol       = "UDP"
    port           = 123
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "SSH to managed runner workers"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [local.subnet_cidr]
  }
}

resource "yandex_iam_service_account" "sa" {
  name      = local.sa_name
  folder_id = local.sa_folder_id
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
  depends_on = [yandex_vpc_default_security_group.gitlab-security-group]

  name                      = local.instance_name
  resource_preset_id        = "s2.micro" # 2 vCPU, 8 GB RAM
  disk_size                 = 30         # GB
  admin_login               = local.instance_login
  admin_email               = local.instance_email
  domain                    = local.instance_domain
  subnet_id                 = yandex_vpc_subnet.subnet.id
  approval_rules_id         = "BASIC"
  backup_retain_period_days = 10
}

resource "yandex_compute_instance" "vm-ubuntu" {
  name        = local.vm_name
  platform_id = "standard-v3" # Intel Ice Lake
  zone        = local.zone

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
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.vm.id]
  }

  metadata = {
    ssh-keys = "${local.vm_username}:${file(local.vm_public_key)}"
  }
}
