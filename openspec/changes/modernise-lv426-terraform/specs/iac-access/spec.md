# Spec Delta

## Purpose

Defines how Terraform for LV-426 is authenticated and where its state lives,
so changes need MFA and no long-lived admin secrets are held anywhere else.

## ADDED Requirements

### Requirement: Terraform runs as the MFA-protected IaC role
Plans and applies SHALL run with temporary credentials from the `LV426-IaC`
role. Only the `lv426-iac` user can assume that role, and only with MFA.
Neither root credentials nor long-lived admin keys SHALL be used.

#### Scenario: Assume without MFA
- **WHEN** the `lv426-iac` user's access key tries to assume `LV426-IaC` without an MFA code
- **THEN** AWS denies the request

#### Scenario: User key used directly
- **WHEN** the `lv426-iac` access key calls any AWS API other than assuming the role
- **THEN** AWS denies the request

### Requirement: IaC identity managed in code
The `LV426-IaC` role, its policy attachment and trust policy, the `lv426-iac`
user and the user's assume-role policy SHALL be defined in the `lv-426-aws`
configuration. Access keys and MFA devices SHALL stay out of Terraform.
Terraform SHALL refuse to destroy the role or the user.

#### Scenario: Adoption shows no changes
- **WHEN** the existing role and user are imported and planned
- **THEN** the plan shows no changes to them

#### Scenario: Secrets kept out of state
- **WHEN** the `lv-426-aws` state is inspected
- **THEN** it contains no access key secret and no MFA seed

### Requirement: State held in HCP Terraform
Each configuration SHALL store its state in the HCP Terraform org `lv-426`:
workspace `lv-426-aws` for account-level resources and `lv-426-minecraft` for
the server. Execution mode is local, and no AWS credentials SHALL be stored in
HCP Terraform.

#### Scenario: Concurrent run
- **WHEN** a second operator starts a plan while another run holds the workspace lock
- **THEN** the second run waits or fails on the lock instead of writing state

#### Scenario: Workspace variables
- **WHEN** the workspace variables are listed
- **THEN** none of them is an AWS credential
