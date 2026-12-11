terraform {
  # 1.9.0 introduced variable validations referring to other variables and locals.
  required_version = ">= 1.9.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3"
    }
    # 3.3.0 introduced the numeric attribute of the random_string resource.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.3"
    }
  }
}
