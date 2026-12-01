locals {
  dev_managed_attachments = merge([
    for role, options in local.dev_iam_roles : {
      for policy in options.managed_policies : "${role}/${policy}" => {
        role   = role
        policy = policy
      }
    }
  ]...)
  dev_inline_roles = toset(keys(local.dev_iam_policies))
}

resource "aws_iam_role" "dev" {
  for_each           = local.dev_iam_roles
  name               = each.value.name
  description        = each.value.description
  assume_role_policy = jsonencode(each.value.trust)
  tags               = local.dev_tags
}

resource "aws_iam_role_policy_attachment" "dev" {
  for_each   = local.dev_managed_attachments
  role       = aws_iam_role.dev[each.value.role].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value.policy}"
}

resource "aws_iam_role_policy" "dev" {
  for_each = local.dev_inline_roles
  name     = "${each.key}-runtime"
  role     = aws_iam_role.dev[each.key].name
  policy   = jsonencode(local.dev_iam_policies[each.key])
}
