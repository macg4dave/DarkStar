# Content

**Owner** — core/content_definition.gd defines shared data. A caller owns a ContentRegistry, calls discover() once per content set and checks returned errors before use. build() accepts typed arrays for explicit sets. A failed rebuild preserves the previous index. ids() sorts for inspection and get_definition(id) returns the shared resource or null.

## Author and inspect

Run cargo dev import on a fresh checkout. Use cargo dev content followed by one of these commands.

| Arguments | Result |
| --- | --- |
| find TERM | Search IDs, categories, tags and paths. Omit TERM to list all |
| show ID | Exported fields, dependencies and script location |
| check [ID] | Validate the set and optionally require a specific definition |
| --demo probe beta | Instantiate off-tree and print a snapshot |

Use --demo before any command to select tests/content/ instead of resources/definitions/. Copy beta.tres alongside it, change id and initial, then check and probe the new ID. Run cargo dev test for both sets and tests/test_content.gd. CLI output includes JSON records and completion lines. Full logs live under .local/.

- Registration is recursive for .tres and .res in the selected directory. Reserve it for definitions. Give each a permanent unique ASCII identifier and category. Use dependencies for required IDs in the same set. Cycles are invalid. Keep ordinary associations separate.
- For a real feature, put its typed ContentDefinition subclass in gameplay/<feature>/, override validate() starting with super.validate(), and check required fields and ranges even with Inspector hints. Copy a compatible resource for each variant. Keep test scripts out of production references.
- Reference reusable scenes under prefabs/ through typed PackedScene fields. The [catalogue](assets.md) owns asset provenance and measurements. Keep models and UI in presentation scenes. Leave decorative instances script-free.

## Runtime boundaries

Compose optional child nodes in feature scenes. Inject validated resources and dependencies explicitly. Treat all shared fields including arrays as read-only. Store mutable values per instance. Follow sample.tscn → SampleState.configure → advance → changed in the test. Use direct commands and typed signals to known listeners. Avoid global dispatch and idle processing.

For repeatable simulation, pass a seeded RNG, use explicit steps and order simultaneous updates by stable entity ID. Keep rendering and wall time outside those steps. The sample uses one command per step.

The spawning owner must assign unique durable entity IDs and retain them across loads. Save a version, entity ID, definition ID and plain state. Migrate older records before binding, reject unknown versions or references, instantiate the definition's scene, configure components and restore values before connecting live listeners. Never serialize node paths or engine instance IDs as identity.

**Status and open work** — discovery, validation and lookup work for demo definitions. Open: resources/definitions holds the placeholder office phone call and the first office props, and packaged discovery is unverified. Startup remains empty. See [Persistence](persistence.md) for campaign state and reconstruction. Native Resources and nodes cover the current needs without plugin lifecycle or synchronization costs. The registry holds strong references including scene dependencies until replaced or released. Profile before adding lazy loading. Include dynamically discovered definitions explicitly in selected-resource exports and verify packaged discovery when a release target exists.
