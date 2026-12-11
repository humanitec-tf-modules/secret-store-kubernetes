# Mock all providers so the tests run without access to a Kubernetes cluster
mock_provider "kubernetes" {
  # The SecretStore CRD is present on the cluster
  mock_data "kubernetes_resources" {
    defaults = {
      objects = [{ metadata = { name = "secretstores.humanitec.io" } }]
    }
  }
}
mock_provider "random" {
  # The mocked result does not honor the length attribute
  mock_resource "random_string" {
    defaults = {
      result = "abcd"
    }
  }
}

# The minimum set of variables
variables {
  secret_store_id   = "my-kubernetes"
  secrets_namespace = "my-secrets"
}

# Default case

run "defaults" {
  command = apply

  # Secret store ID
  assert {
    condition     = length(random_string.secret_store_id_suffix) == 0
    error_message = "No random suffix should be generated if secret_store_id is set"
  }

  # Secrets namespace
  assert {
    condition     = length(kubernetes_namespace_v1.secrets) == 0
    error_message = "Secrets namespace should not be created by default"
  }

  # Secret store
  assert {
    condition = (
      kubernetes_manifest.secret_store[0].manifest.apiVersion == "humanitec.io/v1alpha1" &&
      kubernetes_manifest.secret_store[0].manifest.kind == "SecretStore"
    )
    error_message = "Secret store should be a humanitec.io/v1alpha1 SecretStore"
  }
  assert {
    condition = (
      kubernetes_manifest.secret_store[0].manifest.metadata.name == "my-kubernetes" &&
      kubernetes_manifest.secret_store[0].manifest.metadata.namespace == "humanitec-operator-system"
    )
    error_message = "Secret store should be named secret_store_id and be cluster-wide in the Operator namespace by default"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.metadata.labels["app.humanitec.io/default-store"] == "true" && length(kubernetes_manifest.secret_store[0].manifest.metadata.labels) == 1
    error_message = "Secret store should be labelled as the default store by default"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.spec.kubernetes.namespace == "my-secrets"
    error_message = "Secret store should use secrets_namespace"
  }
  assert {
    condition = (
      length(keys(kubernetes_manifest.secret_store[0].manifest.spec)) == 1 &&
      length(keys(kubernetes_manifest.secret_store[0].manifest.spec.kubernetes)) == 1
    )
    error_message = "Secret store spec should only contain the kubernetes object with the namespace"
  }

  # Outputs
  assert {
    condition = (
      output.secret_store_id == "my-kubernetes" &&
      output.secret_store_namespace == "humanitec-operator-system" &&
      output.secret_store_ready == true &&
      output.secrets_namespace == "my-secrets"
    )
    error_message = "Outputs should use the defaults"
  }
}

# Variations of the secret store

run "generated_secret_store_id" {
  command = apply

  variables {
    secret_store_id = null
  }

  assert {
    condition     = length(random_string.secret_store_id_suffix) == 1 && random_string.secret_store_id_suffix[0].length == 4
    error_message = "A random suffix of four characters should be generated for the secret store ID"
  }
  assert {
    condition = (
      random_string.secret_store_id_suffix[0].upper == false &&
      random_string.secret_store_id_suffix[0].numeric == false &&
      random_string.secret_store_id_suffix[0].special == false
    )
    error_message = "The random suffix of the secret store ID should consist of lowercase letters only"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.metadata.name == "kubernetes-abcd"
    error_message = "Secret store ID should be generated as kubernetes-<random>, got ${kubernetes_manifest.secret_store[0].manifest.metadata.name}"
  }
  assert {
    condition     = output.secret_store_id == "kubernetes-abcd"
    error_message = "Secret store ID output should be the generated ID"
  }
}

run "non_default_store" {
  command = apply

  variables {
    secret_store_default = false
  }

  assert {
    condition     = !can(kubernetes_manifest.secret_store[0].manifest.metadata.labels)
    error_message = "Non-default secret store should not be labelled as the default store"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.metadata.namespace == "humanitec-operator-system"
    error_message = "Non-default secret store should still be cluster-wide by default"
  }
}

run "environment_local_store" {
  command = apply

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "my-app-development"
    secrets_namespace         = "my-app-development-secrets"
  }

  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.metadata.namespace == "my-app-development"
    error_message = "Environment-local secret store should be created in secret_store_namespace"
  }
  assert {
    condition     = !can(kubernetes_manifest.secret_store[0].manifest.metadata.labels)
    error_message = "Environment-local secret store should not be labelled as the default store"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.spec.kubernetes.namespace == "my-app-development-secrets"
    error_message = "Environment-local secret store should use secrets_namespace"
  }
  assert {
    condition     = output.secret_store_namespace == "my-app-development" && output.secrets_namespace == "my-app-development-secrets"
    error_message = "Namespace outputs should be the Environment namespace and the secrets namespace"
  }
}

run "environment_local_store_in_environment_namespace" {
  command = apply

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "my-app-development"
    secrets_namespace         = "my-app-development"
  }

  assert {
    condition = (
      kubernetes_manifest.secret_store[0].manifest.metadata.namespace == "my-app-development" &&
      kubernetes_manifest.secret_store[0].manifest.spec.kubernetes.namespace == "my-app-development"
    )
    error_message = "Environment-local secret store should be able to keep its secrets in the Environment namespace"
  }
}

run "custom_operator_namespace" {
  command = apply

  variables {
    operator_namespace = "humanitec"
    # Only the actual Operator namespace is rejected
    secrets_namespace = "humanitec-operator-system"
  }

  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.metadata.namespace == "humanitec"
    error_message = "Cluster-wide secret store should be created in operator_namespace"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.spec.kubernetes.namespace == "humanitec-operator-system"
    error_message = "Secret store should use secrets_namespace"
  }
  assert {
    condition     = output.secret_store_namespace == "humanitec"
    error_message = "Secret store namespace output should be operator_namespace"
  }
}

# Variations of the secrets namespace

run "create_secrets_namespace" {
  command = apply

  variables {
    secrets_namespace_create = true
  }

  assert {
    condition     = length(kubernetes_namespace_v1.secrets) == 1 && kubernetes_namespace_v1.secrets[0].metadata[0].name == "my-secrets"
    error_message = "Secrets namespace should be created with the name secrets_namespace"
  }
  assert {
    condition = (
      kubernetes_namespace_v1.secrets[0].metadata[0].labels == null &&
      kubernetes_namespace_v1.secrets[0].metadata[0].annotations == null
    )
    error_message = "Secrets namespace should have no labels or annotations by default"
  }
  assert {
    condition     = kubernetes_manifest.secret_store[0].manifest.spec.kubernetes.namespace == "my-secrets"
    error_message = "Secret store should use the created secrets namespace"
  }
  assert {
    condition     = output.secrets_namespace == "my-secrets"
    error_message = "Secrets namespace output should be the name of the created namespace"
  }
}

run "create_secrets_namespace_with_labels_and_annotations" {
  command = apply

  variables {
    secrets_namespace_create = true
    secrets_namespace_labels = {
      "app.kubernetes.io/part-of" = "humanitec"
    }
    secrets_namespace_annotations = {
      "example.com/owner" = "platform-team"
    }
  }

  assert {
    condition     = kubernetes_namespace_v1.secrets[0].metadata[0].labels == tomap({ "app.kubernetes.io/part-of" = "humanitec" })
    error_message = "Secrets namespace should have the labels passed in"
  }
  assert {
    condition     = kubernetes_namespace_v1.secrets[0].metadata[0].annotations == tomap({ "example.com/owner" = "platform-team" })
    error_message = "Secrets namespace should have the annotations passed in"
  }
}

# SecretStore CRD not yet present on the cluster

run "missing_crd" {
  command = apply

  variables {
    secrets_namespace_create = true
  }

  override_data {
    target = data.kubernetes_resources.secret_store_crd
    values = {
      objects = []
    }
  }

  # The check only warns, so the run continues
  expect_failures = [check.secret_store_crd]

  assert {
    condition     = length(kubernetes_manifest.secret_store) == 0
    error_message = "SecretStore should not be created without the CRD"
  }
  assert {
    condition     = output.secret_store_ready == false
    error_message = "secret_store_ready output should be false without the CRD"
  }
  assert {
    condition     = output.secret_store_id == "my-kubernetes" && output.secret_store_namespace == "humanitec-operator-system"
    error_message = "Secret store outputs should be set without the CRD"
  }
  assert {
    condition     = length(kubernetes_namespace_v1.secrets) == 1 && output.secrets_namespace == "my-secrets"
    error_message = "Secrets namespace should be created without the CRD, as it does not depend on the Operator"
  }
}

run "crd_being_deleted" {
  command = apply

  override_data {
    target = data.kubernetes_resources.secret_store_crd
    values = {
      objects = [{ metadata = { name = "secretstores.humanitec.io", deletionTimestamp = "2026-01-01T00:00:00Z" } }]
    }
  }

  expect_failures = [check.secret_store_crd]

  assert {
    condition     = length(kubernetes_manifest.secret_store) == 0
    error_message = "SecretStore should not be created while the CRD is being deleted"
  }
}

# Validation failures

run "rejects_invalid_secret_store_id" {
  command = plan

  variables {
    secret_store_id = "My_Store"
  }

  expect_failures = [var.secret_store_id]
}

run "rejects_too_long_secret_store_id" {
  command = plan

  variables {
    secret_store_id = "a123456789012345678901234567890123456789012345678901234567890123"
  }

  expect_failures = [var.secret_store_id]
}

run "default_store_must_be_cluster_wide" {
  command = plan

  # secret_store_default is true by default
  variables {
    secret_store_cluster_wide = false
    secret_store_namespace    = "my-app-development"
  }

  expect_failures = [var.secret_store_default]
}

run "environment_local_store_requires_namespace" {
  command = plan

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
  }

  expect_failures = [var.secret_store_namespace]
}

run "cluster_wide_store_rejects_namespace" {
  command = plan

  variables {
    secret_store_namespace = "my-app-development"
  }

  expect_failures = [var.secret_store_namespace]
}

run "rejects_invalid_secret_store_namespace" {
  command = plan

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "My_App"
  }

  expect_failures = [var.secret_store_namespace]
}

run "rejects_too_long_secret_store_namespace" {
  command = plan

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "a123456789012345678901234567890123456789012345678901234567890123"
  }

  expect_failures = [var.secret_store_namespace]
}

run "rejects_operator_namespace_as_secret_store_namespace" {
  command = plan

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "humanitec-operator-system"
  }

  expect_failures = [var.secret_store_namespace]
}

run "rejects_custom_operator_namespace_as_secret_store_namespace" {
  command = plan

  variables {
    operator_namespace        = "humanitec"
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "humanitec"
  }

  expect_failures = [var.secret_store_namespace]
}

run "rejects_creating_environment_namespace_as_secrets_namespace" {
  command = plan

  variables {
    secret_store_default      = false
    secret_store_cluster_wide = false
    secret_store_namespace    = "my-app-development"
    secrets_namespace         = "my-app-development"
    secrets_namespace_create  = true
  }

  expect_failures = [var.secrets_namespace_create]
}

run "rejects_invalid_secrets_namespace" {
  command = plan

  variables {
    secrets_namespace = "My_Secrets"
  }

  expect_failures = [var.secrets_namespace]
}

run "rejects_too_long_secrets_namespace" {
  command = plan

  variables {
    secrets_namespace = "a123456789012345678901234567890123456789012345678901234567890123"
  }

  expect_failures = [var.secrets_namespace]
}

run "rejects_operator_namespace_as_secrets_namespace" {
  command = plan

  variables {
    secrets_namespace = "humanitec-operator-system"
  }

  expect_failures = [var.secrets_namespace]
}

run "rejects_custom_operator_namespace_as_secrets_namespace" {
  command = plan

  variables {
    operator_namespace = "humanitec"
    secrets_namespace  = "humanitec"
  }

  expect_failures = [var.secrets_namespace]
}

run "existing_secrets_namespace_rejects_namespace_settings" {
  command = plan

  variables {
    secrets_namespace_labels      = { "app.kubernetes.io/part-of" = "humanitec" }
    secrets_namespace_annotations = { "example.com/owner" = "platform-team" }
  }

  expect_failures = [
    var.secrets_namespace_labels,
    var.secrets_namespace_annotations,
  ]
}

run "rejects_invalid_operator_namespace" {
  command = plan

  variables {
    operator_namespace = "Humanitec"
  }

  expect_failures = [var.operator_namespace]
}

run "rejects_too_long_operator_namespace" {
  command = plan

  variables {
    operator_namespace = "a123456789012345678901234567890123456789012345678901234567890123"
  }

  expect_failures = [var.operator_namespace]
}
