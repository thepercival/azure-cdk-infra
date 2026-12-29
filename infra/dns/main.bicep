targetScope = 'resourceGroup'

@secure()
@minLength(11)
@description('Complete Brevo domain verification TXT value, including the brevo-code: prefix.')
param brevoVerificationRecord string

var recordTtl = 3600
var aliases = [
  { name: 'autoconfig', target: 'autoconfig.webreus.email.' }
  { name: 'autodiscover', target: 'autodiscover.webreus.email.' }
  { name: 'brevo1._domainkey', target: 'b1.cdkdev-nl.dkim.brevo.com.' }
  { name: 'brevo2._domainkey', target: 'b2.cdkdev-nl.dkim.brevo.com.' }
  { name: 'imap', target: 'webreus.email.' }
  { name: 'mail', target: 'webreus.email.' }
  { name: 'pop3', target: 'webreus.email.' }
  { name: 'smtp', target: 'webreus.email.' }
  { name: 'www', target: 'cdkdev.nl.' }
]

module zone 'br/public:avm/res/network/dns-zone:0.6.2' = {
  name: 'cdkdev-public-dns'
  params: {
    name: 'cdkdev.nl'
    enableTelemetry: false
    a: [
      {
        name: '@'
        ttl: recordTtl
        aRecords: [{ ipv4Address: '89.22.114.231' }]
      }
      {
        name: 'db'
        ttl: recordTtl
        aRecords: [{ ipv4Address: '89.22.114.231' }]
      }
    ]
    aaaa: [
      {
        name: '@'
        ttl: recordTtl
        aaaaRecords: [{ ipv6Address: '2a02:2b80:1:0:5652::a6e' }]
      }
    ]
    cname: [for alias in aliases: {
      name: alias.name
      ttl: recordTtl
      cnameRecord: { cname: alias.target }
    }]
    mx: [
      {
        name: '@'
        ttl: recordTtl
        mxRecords: [
          { preference: 10, exchange: 'mx-in-3.webreus.nl.' }
          { preference: 10, exchange: 'mx-in-4.webreus.nl.' }
        ]
      }
    ]
    ns: [
      {
        name: 'home-logistics'
        ttl: recordTtl
        nsRecords: [
          { nsdname: 'ns1.sendinblue.com.' }
          { nsdname: 'ns2.sendinblue.com.' }
        ]
      }
    ]
    srv: [
      {
        name: '_autodiscover._tcp'
        ttl: recordTtl
        srvRecords: [
          { priority: 100, weight: 0, port: 443, target: 'autodiscover.webreus.email.' }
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
      { value: ['v=spf1 include:spf.webreus.email -all'] }
      { value: [brevoVerificationRecord] }
    ]
  }
  dependsOn: [
    zone
  ]
}

output nameServers array = zone.outputs.nameServers
