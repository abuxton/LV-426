# Spec Delta

## Purpose

Keeps the public DNS for abcdevelopment.co.uk (website, blog, Google mail and
the Minecraft name) defined in code and safe from changes that would break live
services.

## ADDED Requirements

### Requirement: Zone and records defined in code
The abcdevelopment.co.uk hosted zone and its records SHALL be defined in
Terraform: MX for Google mail, `mail`, `blog`, `www`, and the Minecraft name.
Existing records SHALL be adopted by import, never recreated.

#### Scenario: Adoption shows no changes
- **WHEN** the existing zone and records are first imported and planned
- **THEN** the plan shows no resources to add, change or destroy for them, apart from reviewed, tag-only updates

#### Scenario: Live resolution unchanged
- **WHEN** the adoption has been applied
- **THEN** public DNS lookups for the apex MX, `mail`, `blog` and `www` return the same answers as before

### Requirement: Live mail cannot be destroyed by Terraform
The hosted zone and the MX record SHALL be protected so that Terraform fails
any plan that would destroy or replace them.

#### Scenario: Destroy attempted
- **WHEN** a plan would destroy or replace the zone or the MX record
- **THEN** Terraform fails the plan

### Requirement: No dangling delegations
The zone SHALL NOT delegate a subdomain to name servers of a hosted zone that
does not exist in the account.

#### Scenario: lv-426 delegation removed
- **WHEN** the change is applied
- **THEN** `lv-426.abcdevelopment.co.uk` has no NS record in the zone

### Requirement: No unrelated resources in the DNS stack
The DNS configuration SHALL NOT manage EC2 key pairs or other resources tied
to retired credentials.

#### Scenario: Key pairs absent
- **WHEN** the `lv-426-aws` configuration is planned
- **THEN** it contains no `aws_key_pair` resources
