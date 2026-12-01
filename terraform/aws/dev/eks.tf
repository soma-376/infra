resource "aws_eks_cluster" "dev" {
  name                          = local.dev_cluster
  role_arn                      = aws_iam_role.dev["eks-cluster"].arn
  version                       = "1.36"
  bootstrap_self_managed_addons = false
  enabled_cluster_log_types     = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = [for subnet in aws_subnet.public : subnet.id]
    security_group_ids      = [aws_security_group.dev["control-plane"].id]
    endpoint_private_access = true
    endpoint_public_access  = false
    public_access_cidrs     = ["0.0.0.0/0"]
  }

  compute_config {
    enabled    = true
    node_pools = []
  }

  kubernetes_network_config {
    ip_family = "ipv4"
    elastic_load_balancing {
      enabled = true
    }
  }

  storage_config {
    block_storage {
      enabled = true
    }
  }

  tags = local.dev_tags

  depends_on = [aws_iam_role_policy_attachment.dev, aws_default_security_group.dev]
}

locals {
  dev_eks_access = {
    eks-node = {
      type   = "EC2"
      groups = null
      policy = "AmazonEKSAutoNodePolicy"
    }
    eks-operator = {
      type   = "STANDARD"
      groups = null
      policy = "AmazonEKSClusterAdminPolicy"
    }
    eks-values-reader = {
      type   = "STANDARD"
      groups = ["pulsemetry:dev:generated-values-reader"]
      policy = null
    }
    eks-delivery-observer = {
      type   = "STANDARD"
      groups = ["pulsemetry:dev:gitops-observer"]
      policy = null
    }
  }
  dev_eks_pods = {
    eks-lbc           = { namespace = "kube-system", service_account = "aws-load-balancer-controller" }
    enrollment        = { namespace = "pulsemetry-dev", service_account = "enrollment-api" }
    telemetry-ingest  = { namespace = "pulsemetry-dev", service_account = "telemetry-ingest" }
    dashboard         = { namespace = "pulsemetry-dev", service_account = "dashboard-api" }
    telemetry-gateway = { namespace = "pulsemetry-dev", service_account = "telemetry-gateway" }
    fluent-bit        = { namespace = "pulsemetry-dev-logs", service_account = "fluent-bit" }
    grafana           = { namespace = "pulsemetry-observability", service_account = "grafana" }
    events            = { namespace = "pulsemetry-observability", service_account = "kubernetes-events" }
  }
}

resource "aws_eks_access_entry" "dev" {
  for_each          = local.dev_eks_access
  cluster_name      = aws_eks_cluster.dev.name
  principal_arn     = aws_iam_role.dev[each.key].arn
  type              = each.value.type
  kubernetes_groups = each.value.groups
  tags              = local.dev_tags
}

resource "aws_eks_access_policy_association" "dev" {
  for_each      = { for role, options in local.dev_eks_access : role => options.policy if options.policy != null }
  cluster_name  = aws_eks_cluster.dev.name
  principal_arn = aws_eks_access_entry.dev[each.key].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/${each.value}"
  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_pod_identity_association" "dev" {
  for_each        = local.dev_eks_pods
  cluster_name    = aws_eks_cluster.dev.name
  namespace       = each.value.namespace
  service_account = each.value.service_account
  role_arn        = aws_iam_role.dev[each.key].arn
  tags            = local.dev_tags
}
