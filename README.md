# payflow-payment-system
Distributed payment &amp; transaction processing system built with Java 21, Spring Boot, Kafka and PostgreSQL. Features idempotent APIs, double-entry ledger, transactional outbox, and fault-tolerant event processing.


# PayFlow

A distributed payment and transaction processing system that supports secure
account-to-account transfers with double-entry ledger accounting.

## Key Features
- Idempotent payment APIs to prevent duplicate transactions
- Concurrency controls for consistent account balances
- Event-driven processing with Apache Kafka (transactional outbox, consumer-side deduplication)
- Fault tolerance: retries, dead-letter queues, recovery handling, reconciliation
- Containerized with Docker, CI/CD with GitHub Actions, infrastructure via Terraform on AWS

## Tech Stack
Java 21, Spring Boot, PostgreSQL, Apache Kafka, Redis, Docker, AWS, Terraform

## Status
🚧 Work in progress. Architecture and features are being built incrementally.
