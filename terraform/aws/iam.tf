# The identity Terraform itself runs as. User lv426-iac can do nothing but
# assume LV426-IaC, and only with MFA. Access keys and the MFA device are
# managed by hand and never belong in this state (see docs/accounts-and-access.md).

resource "aws_iam_user" "lv426_iac" {
  name = "lv426-iac"

  tags = {
    Purpose = "IaC"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "lv426_iac" {
  name                 = "LV426-IaC"
  description          = "LV-426 infrastructure as code; assumed by lv426-iac with MFA"
  max_session_duration = 14400

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = aws_iam_user.lv426_iac.arn }
      Action    = "sts:AssumeRole"
      Condition = { Bool = { "aws:MultiFactorAuthPresent" = "true" } }
    }]
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role_policy_attachment" "lv426_iac_admin" {
  role       = aws_iam_role.lv426_iac.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_user_policy" "assume_lv426_iac_role" {
  name = "assume-lv426-iac-role"
  user = aws_iam_user.lv426_iac.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AssumeIaCRoleWithMFA"
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Resource  = aws_iam_role.lv426_iac.arn
      Condition = { Bool = { "aws:MultiFactorAuthPresent" = "true" } }
    }]
  })
}
