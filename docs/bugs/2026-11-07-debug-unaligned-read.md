# Debug builds stopped at launch reading the block lists' rule files

Status: fixed (0777e67)

Found by the first Thread Sanitizer run in the simulator (step 3c): every
launch of the Debug build trapped within a second with `Fatal error: load
from misaligned raw pointer`, in `FilterRuleStorage.readHeader` (AdGuard's
FilterEngine, vendored), called from `AdvancedRulesEngine.make` on its
large-stack thread. It reads the rule count out of a 4-byte `Data` with
`load(as: UInt32.self)`; such a small `Data` keeps its bytes inline with no
alignment, and `load` requires it. Release builds compile the check out,
which is why the Apple TV never showed it, but the read was undefined
behaviour there too. Fixed by `loadUnaligned` at all six such reads in
FilterEngine (a local change to the vendored copy,
`Vendor/SafariConverterLib/README.md`); `FilterEngineAlignmentTests` fails
if an update brings an aligned load back. Three launches before the fix
crashed three times; after it, the app ran the monkey test.
