###############################################################################
# Remote state.
#
# State lives in S3 with versioning and KMS encryption; DynamoDB provides the
# lock so two engineers (or two pipeline runs) cannot apply concurrently.
# Bootstrap these resources once with infrastructure/terraform/bootstrap.
###############################################################################

terraform {
  backend "s3" {
    bucket         = "ivolve-terraform-state"
    key            = "environments/staging/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "ivolve-terraform-locks"
    encrypt        = true
    kms_key_id     = "alias/ivolve-terraform-state"
  }
}
