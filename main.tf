# Random suffix for the fallback ID of the secret store
resource "random_string" "secret_store_id_suffix" {
  count   = var.secret_store_id == null ? 1 : 0
  length  = 4
  upper   = false
  numeric = false
  special = false
}

locals {
  # ID of the secret store: the ID passed in, or the generated ID
  secret_store_id = var.secret_store_id != null ? var.secret_store_id : "kubernetes-${random_string.secret_store_id_suffix[0].result}"

  # A cluster-wide secret store lives in the Operator namespace, an Environment-local store in the Environment namespace
  secret_store_namespace = var.secret_store_cluster_wide ? var.operator_namespace : var.secret_store_namespace

  # Name of the namespace holding the secrets, read back from the namespace if the module creates it,
  # so that references depend on it existing
  secrets_namespace = var.secrets_namespace_create ? kubernetes_namespace_v1.secrets[0].metadata[0].name : var.secrets_namespace

  # SecretStore resource, see https://developer.humanitec.com/platform-orchestrator/guides/platform-engineers/security/connect-secret-stores/connect-to-kubernetes-secrets/
  secret_store_metadata = merge(
    {
      name      = local.secret_store_id
      namespace = local.secret_store_namespace
    },
    var.secret_store_default ? { labels = { "app.humanitec.io/default-store" = "true" } } : {},
  )
}

# Namespace holding the secrets (secrets_namespace_create = true).
# The Operator service account already has access to Secrets in all namespaces, so no RBAC objects are needed.
resource "kubernetes_namespace_v1" "secrets" {
  count = var.secrets_namespace_create ? 1 : 0
  metadata {
    name        = var.secrets_namespace
    labels      = var.secrets_namespace_labels
    annotations = var.secrets_namespace_annotations
  }
}

# Secret store registration with the Operator

# Guard against the "secretstores" CRD not yet being present on the cluster
data "kubernetes_resources" "secret_store_crd" {
  api_version    = "apiextensions.k8s.io/v1"
  kind           = "CustomResourceDefinition"
  field_selector = "metadata.name=secretstores.humanitec.io"
}

locals {
  secret_store_crd_ready = length([
    for crd in data.kubernetes_resources.secret_store_crd.objects : crd
    if try(crd.metadata.deletionTimestamp, null) == null
  ]) > 0
}

# Shown as a warning in plan/apply output, does not fail the run
check "secret_store_crd" {
  assert {
    condition     = local.secret_store_crd_ready
    error_message = "SecretStore CRD not found or being deleted: the SecretStore is not managed in this run (an existing one will be destroyed). Run apply again once the Operator is installed."
  }
}

resource "kubernetes_manifest" "secret_store" {
  count = local.secret_store_crd_ready ? 1 : 0
  manifest = {
    apiVersion = "humanitec.io/v1alpha1"
    kind       = "SecretStore"
    metadata   = local.secret_store_metadata
    spec = {
      kubernetes = {
        namespace = local.secrets_namespace
      }
    }
  }
}
