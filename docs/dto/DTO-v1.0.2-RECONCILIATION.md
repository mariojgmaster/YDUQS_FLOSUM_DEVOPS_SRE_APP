# DTO 1.0.2 — reconciliation and archival hardening

## Architecture
The target's terminal run summary is not sufficient to authorize a pass. The archive streams up to 50 detail rows per worker, preserving the original private file/shared-page digest and cursor; then an independent keyset scan streams up to 200 compact result identities per worker in class/method/ID order. It detects repeated method identities, including across page boundaries. A separate setup scan preserves setup counts and a bounded failure sample (up to 50); setup is not included in the method count. The compact multiset fingerprint of record IDs and outcomes detects accidental mismatch between captured and independently scanned records; individual page integrity is still verified with SHA-256. No remote POST is replayed.

MethodsCompleted__c / MethodsFailed__c are reconciled from matching individual results when unique. Original summary counts, latest summary and decision remain in the service-managed manifest. A true missing/duplicated/unrecognized result is never converted into a pass. Known remote failures and aborts remain failures/aborts. A partial verified prefix remains readable to the requesting owner, but is not available as a complete comparison/export. Prior paused v1 archives retain their cursor and immutable bytes; legacy pages are audited one at a time.

## Capacity and limitations
6,000 methods: normally 120 detail pages + 30 lightweight pages + setup pages. Each transaction uses bounded payloads, checkpoints and one child Queueable. 10,000 detail rows / 200 detail pages is the current explicit product capacity; scheduler/async quotas, storage, permissions, remote retention and intermittent availability remain external constraints. A watchdog, bounded recovery and foreground retry resume a known job. No design can guarantee a pass if the target has genuinely missing results or fails to provide evidence. Setup failure counts and a bounded sample are retained, not full setup stack traces.

## Homologation
- Validate and deploy in DevSreFeat only. Simulate 6,000 results using unit-test fixtures; real target end-to-end load must still be homologated with an authorized target containing at least 6,000 methods.
- Start a large run, close/reopen the Branch, confirm successive archive pages and independent reconciliation, then verify result, detail, coverage, comparisons and CSV.
- Reproduce incomplete counts using mocked evidence; confirm a complete, unique all-Pass method set reconciles to Passed.
- Verify true missing methods, setup failure, duplicate method identity, temporary callout failure, and interrupted Queueable are never misrepresented as a successful complete snapshot.
- For existing paused runs in the client's org, deploy the reviewed delta via customer governance, open each run as owner and use Arquivar/retomar. No rerun of target tests is necessary while remote records are retained.
