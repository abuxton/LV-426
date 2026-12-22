# Spec Delta

## Purpose

Catches formatting, syntax and lint problems in the Terraform before they reach
master, without giving CI any cloud credentials.

## ADDED Requirements

### Requirement: Checks on every pull request and push to master
Every pull request and every push to master SHALL run, for each Terraform root
module: a format check, an init without a backend, validation, and tflint with
the AWS ruleset. Any failure SHALL fail the run.

#### Scenario: Unformatted code
- **WHEN** a pull request contains Terraform that `terraform fmt -check` would change
- **THEN** the CI run fails

#### Scenario: Invalid configuration
- **WHEN** a pull request contains configuration that fails `terraform validate`
- **THEN** the CI run fails

### Requirement: CI holds no cloud credentials
CI SHALL complete without AWS or HCP Terraform credentials, and none SHALL be
configured for it.

#### Scenario: Fork pull request
- **WHEN** CI runs for a pull request
- **THEN** all checks complete without access to any secret

### Requirement: Same checks available locally
The repository SHALL provide pre-commit hooks that run the same format,
validate and lint checks, plus secret and private-key detection, before a
commit.

#### Scenario: Committing a private key
- **WHEN** a commit adds a file containing a private key or AWS secret
- **THEN** the pre-commit hook blocks the commit
