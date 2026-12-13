output "instance_id" {
  description = "Use this to connect with Session Manager and to filter CloudTrail"
  value       = aws_instance.lab.id
}

output "public_ip" {
  value = aws_instance.lab.public_ip
}

output "bucket_name" {
  value = aws_s3_bucket.lab.id
}

output "role_name" {
  description = "The role name you'll see in the IMDS credentials path"
  value       = aws_iam_role.lab.name
}

output "connect_command" {
  description = "Requires the Session Manager plugin locally; or use EC2 console > Connect > Session Manager"
  value       = "aws ssm start-session --target ${aws_instance.lab.id} --region ${var.region}"
}

output "imds_mode" {
  value = var.imds_tokens == "required" ? "IMDSv2 enforced" : "IMDSv1 allowed (vulnerable)"
}

output "s3_access" {
  value = var.least_privilege ? "Lab bucket only (least privilege)" : "Every bucket in the account (over-permissioned)"
}
