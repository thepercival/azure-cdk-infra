# cdkdev.nl public DNS

The DNS records are defined in `main.bicep`. The delegation of
`home-logistics.cdkdev.nl` points to its Azure DNS nameservers. The child zone
is managed separately in the HomeLogistics repository. Its apex cannot also
be a branding CNAME. Azure manages the zone-apex NS and SOA records.

The `db.cdkdev.nl` A record points to the existing MongoDB VPS. The previous
WebReus website and mail records remain excluded; no replacement website
address, incoming MX record or SPF policy is configured. The child-zone
records are not changed by this template.

The Brevo verification TXT value is supplied from Key Vault, not stored in
Git. Before merging, create the secret `brevo-cdkdev-domain-verification` in
`kv-cdk-v3-dev` with the complete value shown by Brevo, including the
`brevo-code:` prefix. This is not the Brevo API key. The deployment identity
needs DNS deployment permissions and `Microsoft.KeyVault/vaults/deploy/action`
on the vault. Key Vault must permit template deployment.

The parameter is secure in ARM, but the resulting TXT record is public DNS.
The DNS resource properties and change previews can also expose its value to
Azure users with appropriate permissions. Never put API keys in DNS.

## GitHub deployment

Pull requests validate the Bicep templates and parameter reference. Changes
merged into `main` deploy the parent zone through
`.github/workflows/deploy-dns.yml`, using the `dev` GitHub environment and its
Azure OIDC credentials. The pipeline previews resource identifiers before
deployment, without printing record values.

DNSSEC is not enabled by these templates. Plan the registrar DS transition and
rollback before enabling it separately. The deployment uses incremental mode:
removing a record from Bicep does not delete an existing Azure record set.
Plan removals separately and validate changes against Azure nameservers and
public resolvers.
