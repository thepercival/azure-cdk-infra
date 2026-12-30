targetScope = 'resourceGroup'

@secure()
@minLength(11)
@description('Complete Brevo domain verification TXT value, including the brevo-code: prefix.')
param brevoVerificationRecord string

var recordTtl = 3600
var aliases = [
  { name: 'brevo1._domainkey', target: 'b1.cdkdev-nl.dkim.brevo.com.' }
  { name: 'brevo2._domainkey', target: 'b2.cdkdev-nl.dkim.brevo.com.' }
]

module zone 'br/public:avm/res/network/dns-zone:0.6.2' = {
  name: 'cdkdev-public-dns'
  params: {
    name: 'cdkdev.nl'
    enableTelemetry: false
    a: [
      {
        name: 'db'
        ttl: recordTtl
        aRecords: [{ ipv4Address: '89.22.114.231' }]
      }
    ]
    cname: [for alias in aliases: {
      name: alias.name
      ttl: recordTtl
      cnameRecord: { cname: alias.target }
    }]
    ns: [
      {
        name: 'home-logistics'
        ttl: recordTtl
        nsRecords: [
          { nsdname: 'ns1-07.azure-dns.com.' }
          { nsdname: 'ns2-07.azure-dns.net.' }
          { nsdname: 'ns3-07.azure-dns.org.' }
          { nsdname: 'ns4-07.azure-dns.info.' }
        ]
      }
    ]
    txt: [
      {
        name: '_dmarc'
        ttl: recordTtl
        txtRecords: [
          { value: ['v=DMARC1; p=none; rua=mailto:rua@dmarc.brevo.com'] }
        ]
      }
    ]
  }
}

resource dnsZone 'Microsoft.Network/dnsZones@2018-05-01' existing = {
  name: 'cdkdev.nl'
}

resource apexTxt 'Microsoft.Network/dnsZones/TXT@2018-05-01' = {
  parent: dnsZone
  name: '@'
  properties: {
    TTL: recordTtl
    TXTRecords: [
      { value: [brevoVerificationRecord] }
    ]
  }
  dependsOn: [
    zone
  ]
}

output nameServers array = zone.outputs.nameServers
