# The team's own space. Its agents, vaults and keys are separate from other teams'.
resource "anthropic_workspace" "this" {
  name                = var.name
  deletion_protection = var.deletion_protection

  tags = {
    managed_by = "terraform-anthropic-guarded-agent"
  }
}

resource "anthropic_workspace_member" "this" {
  for_each = var.members

  workspace_id   = anthropic_workspace.this.id
  user_id        = each.key
  workspace_role = each.value
}
