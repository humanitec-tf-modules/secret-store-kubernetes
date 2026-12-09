terraform {
  # 1.9.0 introduced variable validations referring to other variables and locals.
  required_version = ">= 1.9.0"

  required_providers {
    # TODO: Relax the version constraints of the hashicorp/* providers again, e.g. to "~> 3".
    # They are pinned to the latest releases before 2026-12-04 due to a security incident.
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "= 3.5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "= 3.9.1"
    }
  }
}
