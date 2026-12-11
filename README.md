# Kubernetes Secrets as an Operator secret store

This repository contains an OpenTofu/Terraform module to connect [Kubernetes Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) in a namespace of the cluster as a secret store to the [Humanitec Operator](https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/humanitec-operator/overview/). It implements the setup described in [Connect to Kubernetes Secrets](https://developer.humanitec.com/platform-orchestrator/guides/platform-engineers/security/connect-secret-stores/connect-to-kubernetes-secrets/).

The module creates:

- The `SecretStore` Kubernetes resource registering the secret store with the Operator, either cluster-wide or Environment-local. It points the Operator at the namespace holding the Kubernetes Secrets, called the secrets namespace
- Optionally, the secrets namespace itself

The module does not create any Kubernetes RBAC objects. The Operator service account already has access to Secrets in all namespaces of the cluster through the RBAC objects of the Operator installation.

> [!NOTE]
> The module does not register the secret store with the Platform Orchestrator. Follow the [instructions](https://developer.humanitec.com/platform-orchestrator/guides/platform-engineers/security/connect-secret-stores/connect-to-kubernetes-secrets/#register-the-secret-store-with-the-platform-orchestrator) to do so, using the same secret store ID. The Platform Orchestrator cannot write secrets to a Kubernetes Secrets store. Create the Kubernetes Secrets in the secrets namespace yourself, and use [secret references](#reference-secrets) to them.

Prerequisites:

- The Humanitec Operator is installed on the cluster, either beforehand or in the same configuration as the module. See [Installation order](#installation-order)
- The secrets namespace exists in the cluster of the Operator, unless the module creates it with `secrets_namespace_create = true`
- For an Environment-local secret store, the Environment namespace exists
- The credentials of the `kubernetes` provider can `list` CustomResourceDefinitions (resource `customresourcedefinitions` in the API group `apiextensions.k8s.io`) cluster-wide, which requires a ClusterRole bound by a ClusterRoleBinding. The module looks up the `SecretStore` CRD on every plan, see [Installation order](#installation-order). If the credentials are restricted to some namespaces, the plan fails with `Forbidden`

The secrets namespace must not be the Operator namespace, which the module verifies. The Operator namespace holds the Secrets of the Operator itself, such as its private key for Driver authentication (if configured) and the credentials of other secret stores, and every Deployment that can use the secret store could read them through secret references. This only restricts the namespace the secret store reads from, i.e. `spec.kubernetes.namespace` of the `SecretStore`. A cluster-wide `SecretStore` resource itself is still located in the Operator namespace.

## Installation order

The module creates the `SecretStore` resource using a `kubernetes_manifest`, which reads the `SecretStore` custom resource definition (CRD) from the cluster during planning. The Humanitec Operator installs this CRD.

So that you can install the Operator in the same OpenTofu/Terraform configuration as the module, the module checks for the CRD during planning. If the CRD is missing, the module skips the `SecretStore`. It still creates the secrets namespace if `secrets_namespace_create` is `true`, shows the warning `SecretStore CRD not found or being deleted`, and returns `false` in the `secret_store_ready` output.

If you install the Operator in the same run as the module, this takes two consecutive applies without any configuration change in between:

1. The first apply installs the Operator, and with it the CRD, and creates the secrets namespace if requested. The warning is expected.
2. The second apply finds the CRD and creates the `SecretStore`.

If the Operator is already installed, a single apply is sufficient.

The module checks for the CRD on every plan, not only on the first one. If a later plan does not find the CRD, or finds it being deleted, e.g. while the Operator is uninstalled and installed again, the plan destroys the `SecretStore` resource it created before, and again only shows the warning `SecretStore CRD not found or being deleted`. Kubernetes deletes all `SecretStore` resources together with their CRD, so the `SecretStore` is gone from the cluster in that case anyway, and the next apply after the CRD is back creates it again. Until then, Deployments using the secret store fail. Review plans showing the warning before applying them, in particular in automated pipelines.

The cluster itself must already exist when you plan the module, as the `kubernetes` provider needs to connect to it. If the same configuration also creates the cluster, apply the cluster first, e.g. using `-target`.

> [!NOTE]
> **Architectural decision**
>
> A provider such as [alekc/kubectl](https://registry.terraform.io/providers/alekc/kubectl), which does not require the CRD to exist at plan time, would allow a single apply. However, it would introduce another external community provider, require users to configure and pass in a second Kubernetes provider, and require an additional module input to order the SecretStore after the Operator installation. It would also need retry handling, as a newly installed CRD can take a moment before the API server accepts resources of its type. The module therefore checks for the CRD instead and accepts a second apply when the Operator is installed in the same run as the module.

## Access of the Operator

With the other secret store types, the Operator gets read/write access to the [default secret store](https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/humanitec-operator/architecture/#the-default-secret-store), and read-only access to any other store. With Kubernetes Secrets, the Operator uses the RBAC permissions of its own service account, which grant it access to Secrets in all namespaces. The module therefore cannot restrict the Operator to read-only access for a non-default store, or to the secrets namespace.

What a Deployment can read is determined by the secret stores instead. A Deployment can reference any Secret in the secrets namespace of every cluster-wide secret store, and of the Environment-local secret stores in its own namespace. Keep this in mind when choosing the secrets namespaces:

- Use a dedicated secrets namespace for the secrets, and do not put any other Secrets into it
- Do not point a cluster-wide secret store at a secrets namespace holding the secrets of a single Environment, see [Environment-local secret stores](#environment-local-secret-stores)
- Control who can create and read Secrets in the secrets namespaces via Kubernetes RBAC. The module does not manage these permissions

## Usage

### Common usage: Default secret store for an existing namespace

This configuration creates a cluster-wide secret store for the Kubernetes Secrets in the existing namespace `humanitec-secrets`. The secret store is the default store of the Operator, as `secret_store_default` is `true` by default.

```hcl
module "my_kubernetes_secret_store" {
  source = "github.com/humanitec-tf-modules/secret-store-kubernetes?ref=vX.Y.Z"
  providers = {
    kubernetes = kubernetes
  }

  secret_store_id   = "my-kubernetes"
  secrets_namespace = "humanitec-secrets"
}
```

The Operator stores its [resource cookies](#resource-cookies) as Kubernetes Secrets in the secrets namespace of the default store.

### Create the secrets namespace

Set `secrets_namespace_create` to `true` to let the module create the secrets namespace. This configuration creates the namespace `humanitec-secrets` with a label and an annotation, and the default secret store for it.

```hcl
module "my_kubernetes_secret_store" {
  source = "github.com/humanitec-tf-modules/secret-store-kubernetes?ref=vX.Y.Z"
  providers = {
    kubernetes = kubernetes
  }

  secret_store_id   = "my-kubernetes"
  secrets_namespace = "humanitec-secrets"

  secrets_namespace_create = true
  secrets_namespace_labels = {
    "app.kubernetes.io/part-of" = "humanitec"
  }
  secrets_namespace_annotations = {
    "example.com/owner" = "platform-team"
  }
}
```

> [!WARNING]
> Deleting a namespace deletes all Secrets in it. If the module creates the secrets namespace, destroying the module, or setting `secrets_namespace_create` to `false` later, deletes all secrets of the secret store. For the default store, this includes the [resource cookies](#resource-cookies) of the Operator. Manage the namespace outside of the module if its lifecycle must be independent of the secret store.

### Non-default secret store

Set `secret_store_default` to `false` to create a cluster-wide secret store that is not the default store, e.g. if you already have a default store. The Operator still has read/write access to the Secrets in its secrets namespace, see [Access of the Operator](#access-of-the-operator).

This configuration adds a non-default secret store for the Kubernetes Secrets in the namespace `shared-secrets` next to the [default secret store](#common-usage-default-secret-store-for-an-existing-namespace) created by another instance of the module.

```hcl
module "my_other_kubernetes_secret_store" {
  source = "github.com/humanitec-tf-modules/secret-store-kubernetes?ref=vX.Y.Z"
  providers = {
    kubernetes = kubernetes
  }

  secret_store_id      = "my-other-kubernetes"
  secret_store_default = false
  secrets_namespace    = "shared-secrets"
}
```

### Environment-local secret stores

An Environment-local secret store is located in the namespace of an Environment, so that only Deployments into that namespace can use it. It cannot be the default store, so `secret_store_default` must be set to `false`. The Operator always needs a cluster-wide [default secret store](https://developer.humanitec.com/platform-orchestrator/docs/integration-and-extensions/humanitec-operator/architecture/#the-default-secret-store) in addition to any Environment-local stores.

Environment-local stores only isolate the Environments from each other if the secrets of each Environment are located in a separate secrets namespace that only the Environment-local store of that Environment points to. If a cluster-wide secret store points to the same namespace, any Deployment can read these secrets through it. This includes the default store, so do not use its secrets namespace for the secrets of an Environment.

This configuration creates the default secret store for the namespace `humanitec-secrets`, and one Environment-local secret store per Environment namespace. Each Environment-local store uses its own secrets namespace, e.g. `my-app-development-secrets`, which the module creates.

```hcl
locals {
  environment_namespaces = toset(["my-app-development", "my-app-staging"])
}

# Default secret store, holding shared secrets and the resource cookies of the Operator
module "my_kubernetes_secret_store" {
  source = "github.com/humanitec-tf-modules/secret-store-kubernetes?ref=vX.Y.Z"
  providers = {
    kubernetes = kubernetes
  }

  secret_store_id   = "my-kubernetes"
  secrets_namespace = "humanitec-secrets"
}

# Environment-local secret stores, each with its own secrets namespace
module "my_environment_kubernetes_secret_store" {
  source = "github.com/humanitec-tf-modules/secret-store-kubernetes?ref=vX.Y.Z"
  providers = {
    kubernetes = kubernetes
  }
  for_each = local.environment_namespaces

  secret_store_id           = "my-kubernetes-${each.key}"
  secret_store_default      = false
  secret_store_cluster_wide = false
  secret_store_namespace    = each.key

  secrets_namespace        = "${each.key}-secrets"
  secrets_namespace_create = true
}
```

You can also keep the secrets of an Environment in the Environment namespace itself by setting `secrets_namespace` to the `secret_store_namespace`. `secrets_namespace_create` must then be `false`, as the module must not manage the Environment namespace, which the module verifies. Then Deployments into that namespace can reference all Secrets in it, including those created by the Operator and other tools for the Deployment, e.g. the credentials Secrets of other Environment-local secret stores. A dedicated secrets namespace keeps the secrets separate from these.

### Reference secrets

Create the Kubernetes Secrets you want to reference in the secrets namespace, e.g. using the `secrets_namespace` output of the module:

```hcl
resource "kubernetes_secret_v1" "my_database_credentials" {
  metadata {
    name      = "my-database-credentials"
    namespace = module.my_kubernetes_secret_store.secrets_namespace
  }
  data_wo = {
    password = ephemeral.random_password.my_database_password.result
  }
  data_wo_revision = 1
}
```

Reference a secret by the name of the Kubernetes Secret and the key of the value in it, separated by `/`, in a [secret reference](https://developer.humanitec.com/platform-orchestrator/docs/platform-orchestrator/security/secret-references/):

```json
{
  "store": "my-kubernetes",
  "ref": "my-database-credentials/password"
}
```

### Resource cookies

The Operator stores the [resource cookies](https://developer.humanitec.com/platform-orchestrator/guides/platform-engineers/security/connect-secret-stores/connect-to-kubernetes-secrets/#resource-cookies) in the secrets namespace of the default store. Each resource cookie is a Kubernetes Secret named `<resource-gures-id>.cookies.<driver-org>.<driver-id>`, holding the cookie under the key `value`. Do not delete these Secrets, and do not use names following this pattern for your own secrets.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_kubernetes"></a> [kubernetes](#requirement\_kubernetes) | ~> 3 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.3 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [kubernetes_manifest.secret_store](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/resources/manifest) | resource |
| [kubernetes_namespace_v1.secrets](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/resources/namespace_v1) | resource |
| [random_string.secret_store_id_suffix](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string) | resource |
| [kubernetes_resources.secret_store_crd](https://registry.terraform.io/providers/hashicorp/kubernetes/latest/docs/data-sources/resources) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_operator_namespace"></a> [operator\_namespace](#input\_operator\_namespace) | Name of the Kubernetes namespace of the Humanitec Operator. | `string` | `"humanitec-operator-system"` | no |
| <a name="input_secret_store_cluster_wide"></a> [secret\_store\_cluster\_wide](#input\_secret\_store\_cluster\_wide) | Whether the secret store is cluster-wide, i.e. usable by all Deployments onto the cluster. A cluster-wide store is created in the `operator_namespace`. If `false`, the store is Environment-local and created in `secret_store_namespace`, so it can only be used by Deployments into that namespace. | `bool` | `true` | no |
| <a name="input_secret_store_default"></a> [secret\_store\_default](#input\_secret\_store\_default) | Whether the secret store is the default secret store of the Operator. Only a cluster-wide secret store can be the default store, so set it to `false` for an Environment-local store. The Operator stores resource cookies as Kubernetes Secrets in the `secrets_namespace` of the default store. | `bool` | `true` | no |
| <a name="input_secret_store_id"></a> [secret\_store\_id](#input\_secret\_store\_id) | ID of the secret store. It is the name of the Kubernetes `SecretStore` resource and the `store` value used in secret references. If you also register the secret store with the Platform Orchestrator, use the same ID there. If not set, the module generates an ID in the pattern `kubernetes-<random>`, with `<random>` being a random string of four lowercase letters, e.g. `kubernetes-kxqp`. Use the `secret_store_id` output to read it. | `string` | `null` | no |
| <a name="input_secret_store_namespace"></a> [secret\_store\_namespace](#input\_secret\_store\_namespace) | Name of the Kubernetes namespace of the Environment for an Environment-local secret store. Required if `secret_store_cluster_wide` is `false`, must not be set otherwise. The namespace must exist. It must not be the `operator_namespace`, as the Operator treats a `SecretStore` in its own namespace as cluster-wide. | `string` | `null` | no |
| <a name="input_secrets_namespace"></a> [secrets\_namespace](#input\_secrets\_namespace) | Name of the Kubernetes namespace holding the Kubernetes Secrets of the secret store. It must be located in the cluster of the Operator. It must exist unless `secrets_namespace_create` is `true`. It must not be the `operator_namespace`, as every Deployment that can use the secret store could then read the Secrets of the Operator, such as its private key and the credentials of other secret stores. This only restricts the namespace the secret store reads from: a cluster-wide `SecretStore` resource itself is still created in the `operator_namespace`. | `string` | n/a | yes |
| <a name="input_secrets_namespace_annotations"></a> [secrets\_namespace\_annotations](#input\_secrets\_namespace\_annotations) | Annotations to assign to the Kubernetes namespace created by the module. Only used if `secrets_namespace_create` is `true`. | `map(string)` | `null` | no |
| <a name="input_secrets_namespace_create"></a> [secrets\_namespace\_create](#input\_secrets\_namespace\_create) | Whether to create the Kubernetes namespace `secrets_namespace`. If `false`, the namespace must exist. Destroying the module, or setting it to `false` later, deletes the namespace together with all Secrets in it, including the resource cookies of the default store. Must be `false` if `secrets_namespace` is the `secret_store_namespace`, as the module must not manage the Environment namespace. | `bool` | `false` | no |
| <a name="input_secrets_namespace_labels"></a> [secrets\_namespace\_labels](#input\_secrets\_namespace\_labels) | Labels to assign to the Kubernetes namespace created by the module. Only used if `secrets_namespace_create` is `true`. | `map(string)` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_secret_store_id"></a> [secret\_store\_id](#output\_secret\_store\_id) | ID of the secret store, i.e. the name of the Kubernetes `SecretStore` resource. This is either `secret_store_id` or the generated ID. Use it as the `store` in secret references. |
| <a name="output_secret_store_namespace"></a> [secret\_store\_namespace](#output\_secret\_store\_namespace) | Name of the Kubernetes namespace of the `SecretStore` resource. This is the Operator namespace for a cluster-wide store, or the Environment namespace for an Environment-local store. |
| <a name="output_secret_store_ready"></a> [secret\_store\_ready](#output\_secret\_store\_ready) | Whether the module manages the `SecretStore` resource. This is `false` if the `SecretStore` CRD was not present on the cluster during planning. In that case, apply the configuration again once the Operator is installed. See [Installation order](#installation-order). |
| <a name="output_secrets_namespace"></a> [secrets\_namespace](#output\_secrets\_namespace) | Name of the Kubernetes namespace holding the Kubernetes Secrets of the secret store. Create the Secrets you want to reference in this namespace. |
<!-- END_TF_DOCS -->
