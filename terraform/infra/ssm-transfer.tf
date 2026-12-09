# Created by. Seob

resource "aws_s3_bucket" "ansible_ssm_transfer" {
  bucket = "eip-ansible-ssm-transfer-236608206962-eu-central-1"
}

resource "aws_s3_bucket_public_access_block" "ansible_ssm_transfer" {
  bucket                  = aws_s3_bucket.ansible_ssm_transfer.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ansible_ssm_transfer" {
  bucket = aws_s3_bucket.ansible_ssm_transfer.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
