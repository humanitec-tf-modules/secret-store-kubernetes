# Validation of Kubernetes names

locals {
  # RFC 1123 DNS label, as used by Kubernetes for names of namespaces and most resources: lowercase alphanumeric
  # characters or '-', starting and ending with an alphanumeric character, at most 63 characters long
  dns1123_label_regex = "^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$"
  dns1123_label_error = "must consist of lowercase alphanumeric characters or '-', start and end with an alphanumeric character, and be at most 63 characters long"
}

# Secret store

variable "secret_store_id" {
  description = "ID of the secret store. It is the name of the Kubernetes `SecretStore` resource and the `store` value used in secret references. If you also register the secret store with the Platform Orchestrator, use the same ID there. If not set, the module generates an ID in the pattern `kubernetes-<random>`, with `<random>` being a random string of four lowercase letters, e.g. `kubernetes-kxqp`. Use the `secret_store_id` output to read it."
  type        = string
  nullable    = true
  default     = null

  validation {
    condition     = var.secret_store_id == null || can(regex(local.dns1123_label_regex, var.secret_store_id))
    error_message = "secret_store_id ${local.dns1123_label_error}"
  }
}
variable "secret_store_cluster_wide" {
  description = "Whether the secret store is cluster-wide, i.e. usable by all Deployments onto the cluster. A cluster-wide store is created in the `operator_namespace`. If `false`, the store is Environment-local and created in `secret_store_namespace`, so it can only be used by Deployments into that namespace."
  type        = bool
  nullable    = false
  default     = true
}
variable "secret_store_namespace" {
  description = "Name of the Kubernetes namespace of the Environment for an Environment-local secret store. Required if `secret_store_cluster_wide` is `false`, must not be set otherwise. The namespace must exist. It must not be the `operator_namespace`, as the Operator treats a `SecretStore` in its own namespace as cluster-wide."
  type        = string
  nullable    = true
  default     = null

  validation {
    condition     = var.secret_store_cluster_wide ? var.secret_store_namespace == null : var.secret_store_namespace != null
    error_message = "secret_store_namespace must be set if secret_store_cluster_wide is false, and must not be set otherwise"
  }

  validation {
    condition     = var.secret_store_namespace == null || can(regex(local.dns1123_label_regex, var.secret_store_namespace))
    error_message = "secret_store_namespace ${local.dns1123_label_error}"
  }

  validation {
    condition     = var.secret_store_namespace != var.operator_namespace
    error_message = "secret_store_namespace must not be the operator_namespace, as the Operator treats a SecretStore in its own namespace as cluster-wide, so every Deployment could use it. Use the namespace of the Environment for an Environment-local secret store"
  }
}
variable "secret_store_default" {
  description = "Whether the secret store is the default secret store of the Operator. Only a cluster-wide secret store can be the default store, so set it to `false` for an Environment-local store. The Operator stores resource cookies as Kubernetes Secrets in the `secrets_namespace` of the default store."
  type        = bool
  nullable    = false
  default     = true

  validation {
    condition     = !var.secret_store_default || var.secret_store_cluster_wide
    error_message = "secret_store_default can only be true if secret_store_cluster_wide is true. An Environment-local secret store cannot be the default store, so set secret_store_default to false"
  }
}

# Secrets namespace

variable "secrets_namespace" {
  description = "Name of the Kubernetes namespace holding the Kubernetes Secrets of the secret store. It must be located in the cluster of the Operator. It must exist unless `secrets_namespace_create` is `true`. It must not be the `operator_namespace`, as every Deployment that can use the secret store could then read the Secrets of the Operator, such as its private key and the credentials of other secret stores. This only restricts the namespace the secret store reads from: a cluster-wide `SecretStore` resource itself is still created in the `operator_namespace`."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex(local.dns1123_label_regex, var.secrets_namespace))
    error_message = "secrets_namespace ${local.dns1123_label_error}"
  }

  validation {
    condition     = var.secrets_namespace != var.operator_namespace
    error_message = "secrets_namespace must not be the operator_namespace, as every Deployment that can use the secret store could then read the Secrets of the Operator. Use a dedicated namespace for the secrets"
  }
}
variable "secrets_namespace_create" {
  description = "Whether to create the Kubernetes namespace `secrets_namespace`. If `false`, the namespace must exist. Destroying the module, or setting it to `false` later, deletes the namespace together with all Secrets in it, including the resource cookies of the default store. Must be `false` if `secrets_namespace` is the `secret_store_namespace`, as the module must not manage the Environment namespace."
  type        = bool
  nullable    = false
  default     = false

  validation {
    condition     = !var.secrets_namespace_create || var.secrets_namespace != var.secret_store_namespace
    error_message = "secrets_namespace_create must be false if secrets_namespace is the secret_store_namespace. Otherwise, the module would manage the Environment namespace, and destroying the module would delete it together with all workloads in it"
  }
}
variable "secrets_namespace_labels" {
  description = "Labels to assign to the Kubernetes namespace created by the module. Only used if `secrets_namespace_create` is `true`."
  type        = map(string)
  nullable    = true
  default     = null

  validation {
    condition     = var.secrets_namespace_labels == null || var.secrets_namespace_create
    error_message = "secrets_namespace_labels must only be set if secrets_namespace_create is true"
  }
}
variable "secrets_namespace_annotations" {
  description = "Annotations to assign to the Kubernetes namespace created by the module. Only used if `secrets_namespace_create` is `true`."
  type        = map(string)
  nullable    = true
  default     = null

  validation {
    condition     = var.secrets_namespace_annotations == null || var.secrets_namespace_create
    error_message = "secrets_namespace_annotations must only be set if secrets_namespace_create is true"
  }
}

# Operator

variable "operator_namespace" {
  description = "Name of the Kubernetes namespace of the Humanitec Operator."
  type        = string
  nullable    = false
  default     = "humanitec-operator-system"

  validation {
    condition     = can(regex(local.dns1123_label_regex, var.operator_namespace))
    error_message = "operator_namespace ${local.dns1123_label_error}"
  }
}
