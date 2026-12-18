# Achievement #3 — exam topic: CORBA

Achievement: self-study one of the failed/legacy distributed-systems
projects (Gnutella, COBRA/CORBA, FAFNER, I-WAY, Legion) and tell the
examiner about it when the oral answer lands on a borderline grade.
If the topic overlaps with another student's, only facts they didn't
mention count — so depth beyond the Wikipedia summary is what matters.

All five topics were already taken in the group's sheet (CORBA went to
Dublenski). CORBA still looked like the best pick: largest body of
material, easiest to find facts nobody else will tell. Name goes into
the «РВС» sheet as second entry in the CORBA row (or ask for a 6th topic).

## Talk track (30-60s)

1. CORBA = OMG's attempt (from 1989/1991) at a universal object bus:
   IDL + ORB + IIOP, language- and OS-neutral.
2. Internals: IDL -> stub/skeleton, IOR object references, CDR
   endianness encoding, POA, services (Naming, Transactions, Events).
3. Why it failed: committee design, vendor-specific extensions breaking
   the very interop it promised, RMI/DCOM/SOAP competition, CCM arriving
   too late to fight EJB.
4. What survived: Java RMI-IIOP, OMG's DDS (lives on in ROS 2), plus
   avionics/telecom legacy installs.

## Second-tier facts (the ones nobody else tells)

- **DII/DSI + Interface Repository**: invoke without generated stubs —
  IDL metadata browsable at runtime. Rarely mentioned, core to how
  scripting languages bridged in.
- **BOA -> POA**: the Basic Object Adapter wasn't portable — every vendor
  activated servers differently. POA added servant managers and
  lifespan policies; that rewrite tells you how vendor-locked the early
  standard really was.
- **CDR receiver-makes-right**: GIOP carries an endianness flag; the
  receiver converts. IOR embeds the IIOP version. BiDir GIOP existed for
  callbacks through firewall-ish paths.
- **CORBA Services reality check**: ~15 object services spec'd (Naming,
  Trading, Events/Notification, OTS, Security, PSS, Lifecycle,
  Concurrency…); deployments mostly used Naming + Events + maybe OTS.
- **CCM (CORBA 3, 2002)**: component model with ports/facets/receptacles
  and containers — a late answer to EJB that arrived after the war was
  lost.
- **Failure modes worth naming**: spec-by-committee; interop bugs
  *between ORBs* (ironic); no mainstream free implementation early on;
  IOR-string bootstrapping instead of real discovery; CCM too late.
- **Living legacy**: RMI-IIOP inside Java EE; DDS/ROS 2 as the spiritual
  successor; TAO/omniORB/JacORB still maintained; avionics and telecom.
- **Design-by-committee anecdote**: `resolve_initial_references()` —
  the standard couldn't even agree on how to bootstrap object
  references, so that call became the canonical workaround.
