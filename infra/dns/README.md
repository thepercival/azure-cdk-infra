# cdkdev.nl public DNS

This standalone template manages the parent zone. DNSSEC is disabled by
default and must be explicitly enabled after the registrar transition has
been agreed. The template does not change the registrar's nameservers or DS
record. It requires complete record sets as parameters; no live values or
verification codes are stored here.
Record parameters follow the Azure Verified Module
[DNS zone schema](https://github.com/Azure/bicep-registry-modules/tree/main/avm/res/network/dns-zone).

Review the existing records, child delegations and DNSSEC migration before
deploying. The current
`home-logistics.cdkdev.nl` delegation must remain intact until its replacement
is ready. Zone-apex NS and SOA records are managed by Azure, not the `ns`
parameter. Do not copy DNSSEC-generated records from the current provider.
Provide child DS records in `childDelegationSigners` only after verifying the
child's actual signing keys and the transition plan. Removing an entry from
this parameter does not delete an existing record in an incremental deployment.

Azure's signing keys will differ from the previous provider's keys. Plan and
validate the registrar's DS and nameserver transition before changing either,
including cache expiry and rollback. Validate records directly against all
assigned Azure nameservers and public resolvers after deployment.

## GitHub deployment

Pull requests validate both templates; changes merged into `main` deploy the
parent zone through `.github/workflows/deploy-dns.yml` using the `dev` GitHub
environment and its Azure OIDC credentials. Configure the environment secret
`CDKDEV_DNS_PARAMETERS` with a complete ARM JSON parameters file before
merging. Keep this file and verification values out of the repository.

The workflow requires all record arrays, an empty `childDelegationSigners`
array and an explicit `enableDnssec: false`; enabling DNSSEC later requires a
reviewed workflow change and a registrar plan. The parameters are used by
Azure Resource Manager and may be visible in deployment history. DNS records
are public. Restrict access to the GitHub environment and Azure deployments.
The deployment uses incremental mode: removing a record from an array does not
delete an existing Azure record set. Plan removals separately.
