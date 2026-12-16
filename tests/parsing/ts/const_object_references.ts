const SEED_IDS = {
  first: "a",
  second: "b",
  nested: { third: [1, 2, 3] },
};
const LIMIT = 10;

use(SEED_IDS.first);
use(SEED_IDS.second);
use(SEED_IDS.nested);
use(SEED_IDS, LIMIT);
