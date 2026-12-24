import { fixture, plan } from '../long-context/fixtures.mjs';
import { writeFileSync } from 'node:fs';
const data=plan.cases.map(c=>fixture(c));
writeFileSync(process.argv[2], JSON.stringify(data));
