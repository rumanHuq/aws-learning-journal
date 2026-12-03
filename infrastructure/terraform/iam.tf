data "aws_iam_policy_document" "executor_trust" {
  statement {
    effect = "Allow"
    principals {
      type = "AWS"
      identifiers = [
        var.executor_principal_arn
      ]
    }
    actions = ["sts:AssumeRole"]
  }
}

data "aws_iam_policy_document" "executor_permission" {
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]
    resources = ["${aws_s3_bucket.images.arn}/*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [aws_s3_bucket.images.arn]
  }
}

# executor managed policy
resource "aws_iam_policy" "executor" {
  name        = "executor-permission"
  description = "Read/write access to the images bucket"
  policy      = data.aws_iam_policy_document.executor_permission.json
}

resource "aws_iam_role" "executor" {
  name               = "executor"
  assume_role_policy = data.aws_iam_policy_document.executor_trust.json
}

resource "aws_iam_role_policy_attachment" "executor" {
  role       = aws_iam_role.executor.name
  policy_arn = aws_iam_policy.executor.arn
}
