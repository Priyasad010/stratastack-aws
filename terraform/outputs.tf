output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint (reachable only from the app tier)"
  value       = aws_db_instance.postgres.endpoint
}

output "asg_name" {
  description = "Auto Scaling Group name (used by the app-deploy workflow)"
  value       = aws_autoscaling_group.app.name
}
