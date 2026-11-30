# TBL1+ and ETCS in Belgium — reference notes for the simulator

Research date: 2026-11-29. Scope: what TBL1+ and the Belgian ETCS deployment actually do, at
the level of detail needed to model them without inventing rules.

## 0. How to read the confidence tags

| Tag | Meaning |
|---|---|
| **VERIFIED** | Stated explicitly in a primary document that was read in full (Infrabel specification, Infrabel ESC test description, Infrabel national-requirements document, law), URL given. |
| **SECONDARY** | From a reputable secondary source (trade press, Wikipedia with references, supplier press release). Consistent with primary sources but not itself normative. |
| **INFERRED** | Not stated; follows necessarily from a verified rule. Flagged so it can be checked before shipping. |
| **UNCERTAIN** | Sources conflict, or the source is ambiguous / badly extracted. Do not treat as fact. |
| **UNKNOWN** | No source found. Do not fill the gap by guessing. |

The single most important framing point: **TBL1+ is not a scaled-down ETCS.** It has no
movement authority, no target speed, no distance-to-target, no gradient and no braking curve.
It transmits a *code for the aspect of one signal* and reacts at that signal. Everything that
looks like "a curve" in a simulator has to be invented by the simulator, and if the simulator
shows one, it is wrong.

---

# Part A — TBL1+

## A.1 What it is, and what it is not

**VERIFIED.** TBL1+ is the Belgian national train protection system for the *conventional*
network (the high-speed lines, LGV, are explicitly excluded). Its stated objective is to reduce
the probability of passing a danger point (DP) by generalising the MEMOR-STOP functions:

> "L'objectif de la TBL1+ est d'augmenter la sécurité du réseau ferroviaire conventionnel en
> réduisant la probabilité du dépassement d'un point dangereux DP (non inclues les LGV)"
> — SG_TBL1+ Rel 3.4, §1.1

It is explicitly a migration vehicle towards ETCS:

> "système national conçu pour permettre la migration vers le système ETCS 1" — §1, same document.

Source: <https://infrabel.be/sites/default/files/wysiwyg-files/20110301_SG_TBL1%2B_Ver_01_03_11_FR_Rel_3_4_signed.pdf>
(French original, 60 pp. A Dutch twin, `AS_TBL1+ … NL Ver 3.4`, exists; its URL was not
re-verified and is therefore not cited here.)

### The three functions (VERIFIED, §1.1)

| Function | What it does |
|---|---|
| **MEMOR** | Repetition of the signal aspect in the cab; memorisation of a restrictive aspect that has been passed; monitoring of the driver's acknowledgement ("vigilance"); automatic stop if the acknowledgement is not given. |
| **STOP** | Automatic stop (emergency braking) if a signal imposing stop is passed irregularly. |
| **CVR** (*Contrôle de Vitesse Réduite*) | Speed control at 40 km/h on approach to a main-line signal covering the DP that is closed **or open in petit mouvement (P.M.)**, with emergency braking if that speed is exceeded. |

### Relationship to the older systems (SECONDARY, consistent)

- **Memor / crocodile** — warning only, no automatic stop.
- **TBL1** — Memor + Stop.
- **TBL1+** — Memor + Stop + CVR. Added from 2005; by the end of 2015 all main nodes were
  equipped; TBL1 and crocodile are being removed progressively.
  <https://ertms.be/members/infrabel-belgium>

Infrabel's own open-data descriptions say the same in one line: Memor = warning; TBL1 =
warning + automatic stop; TBL1+ = warning + automatic stop + **discrete speed control at
certain locations (approach to a signal)**.
<https://opendata.infrabel.be/explore/dataset/automatische-beveiligingssytemen/>

### Safety classification (VERIFIED, §1.4 and annex)

SIL 0, described as a "driving aid" under EN 50126 — i.e. it is *not* a SIL-rated ATP in the
ETCS sense. Target: fewer than 1 unsafe failure per 50,000 h and fewer than 1 spurious
emergency brake per 50,000 h. Useful for a simulator only as a justification for why TBL1+
never supervises speed between signals.

## A.2 Trackside equipment at one signal

**VERIFIED** (§2.1–2.5). Two balise groups per equipped signal:

| Group | Position | Content |
|---|---|---|
| **TBL1+ SBG** (*signal balise group*) | At the signal, in the four-foot | Code for the aspect actually shown by that signal |
| **TBL1+ IBG** (*infill balise group*) | **300 m [+0, −50 m] upstream** of the signal | Same family of codes; used for the 40 km/h approach check and to refresh the aspect |

- A balise group always contains **at least 2 balises** (needed to determine direction of
  travel). For a TBL1+-only group the spec gives `N_TOTAL = 001`, i.e. **exactly 2 balises**
  (§2.5.1). Groups shared with ETCS can be longer.
- Balises are **fixed (FB)** or **switchable (SB)**. Switchable where the telegram must follow
  the aspect; driven by a **LEU** (Lineside Electronic Unit) fed from the interlocking.
- Placement is per signal, not per block section. There is no continuous transmission.

**VERIFIED — the code is aspect-dependent, not fixed.** The telegram is a ETCS **packet 44**
with `NID_XUSER = 13`, `L_PACKET = 48 bits`, of which a 16-bit "TBL1+ field" carries the code:
two bytes, each an HD=4-coded hex digit (0→`0F`, 1→`11`, 2→`22`, 3→`3C`, 4→`44`, 5→`5A`,
6→`69`, 7→`C3`, 8→`88`, 9→`96`, A→`A5`). One P44 per group per direction.

**Coexistence with ETCS (VERIFIED, §2.3.2):** the same Eurobalise can carry ETCS packets and a
P44. But **P41 and P44 must never be in the same balise group**. If a telegram contains both,
the P44 is handled by the TBL1+ function.

**Distances are the ones that matter for track modelling:** SBG at the signal, IBG at 300 m
(−50/+0). Nothing at 1000 m, nothing at braking distance.

## A.3 What is actually transmitted — TAB 5

**VERIFIED** (§2.6.1.2, TAB 5, pp. 24–26). The code is two hex digits:

- **First digit = signal family / direction**
  - `0` = VNS — *Voie Normale*, normal direction
  - `1` = CVT — *Contre Voie*, wrong-direction running on a bidirectional track
  - `2` = SAI — small-signal family
  - `3` = SAS / PSA — small-signal and *petit signal d'arrêt* family
  - `4` = zone / system messages (`44` in, `45` out, `46` balise fault, `47` reserved)
  - `5` = border and mode switching (`50`–`5A`)
  - `99` = no message (diagnostic)
- **Second digit = the aspect**

Main rows (VERIFIED, verbatim reactions):

| Code | Aspect / type | Onboard reaction |
|---|---|---|
| `00` | Red, GS, VNS | **FU** (emergency brake) |
| `01` | Red + white, or approach to a closed GS | **CVR** (= FU if v > 40 km/h) |
| `02` | Two yellows | Vigilance check + NCV |
| `03` | Vertical yellow-green | Vigilance check + NCV |
| `04` | One green | Gong ("voie libre") + NCV |
| `05` | Two greens | Gong + NCV |
| `06` | Horizontal yellow-green | Vigilance check + NCV |
| `10`–`16` | Same aspects, CVT (wrong direction) | Same as `00`–`06` |
| `22`–`26` | SAI variants | Vigilance (gong for greens); **CVR kept only if already active before the signal** |
| `30` | Red, SAS | **FU** |
| `33` | Two oblique whites, PSA | CVR kept only if already active |
| `34` | One yellow, SAS | Gong; CVR kept only if already active |
| `36` / `3A` | PM limit board or two horizontal whites, PSA | **FU if the onboard was already in CVR before the signal** |
| `44` | Enter P44 zone | Crocodile processing inhibited |
| `45` | Leave P44 zone (or invalid LEU combination) | Crocodile processing re-enabled |
| `46` | No info from LEU (balise fault) | Crocodile processing inhibited |
| `50`–`53` | ON_TBL1+_NL/GER/FR/LUX | TBL1+ active, NCV, P44 + crocodile processed; "V" lamp lit |
| `54`–`57`, `5A` | OFF_TBL1+_NL/GER/FR/LUX/XXX | Falls back to **MEMOR** only (per A.M. of 30/07/2010) |
| `58` | ON_TBL1+_NCV | TBL1+ active, NCV; "V<40" lamp lit |
| `59` | ON_TBL1+_CVR | TBL1+ active, CVR; "V<40" lamp lit |
| reserved (`07`, `17`, `27`, `2A`, `37`…) | — | Vigilance + NCV, or FU, per row |
| unused (`40`–`43`, `48`–`4A`, `6A`–`98`) | — | Silently discarded, no reaction |

**What is NOT in the telegram:** no speed limit value, no gradient, no distance to target, no
target speed, no movement authority, no train data, no line identifier. The 40 km/h figure is
not transmitted as a number — it is implied by the code, and 40 km/h is a fixed constant of the
onboard equipment.

**On the "petit mouvement" question.** Dutch Wikipedia claims that with TBL1+ the driver can no
longer tell grand mouvement from petit mouvement in the cab, and that a train cleared for GM can
therefore still pass a signal that imposes stop in PM.
<https://nl.wikipedia.org/wiki/TBL_1%2B> That is **partly outdated**: TAB 5 has dedicated PM
codes (`36`, `3A`) which force FU when the onboard was already in CVR. What TBL1+ genuinely
does not do is *display* the movement type; it only reacts to it. Treat the Wikipedia sentence
as SECONDARY and superseded in detail.

## A.4 Driver experience in the cab

**VERIFIED** (§3.3, TAB 10). Lamps: `LGLJM` (yellow memorisation), `LRLM` (red memorisation),
`LCVR` (V<40 active), `LNCV` (V<40 inhibited), `KTBL1+` (equipment fault), plus the `GVL` gong.
Buttons: `BAC` (acknowledge), `BFC` (temporary disable), `BLJ`, `BLR` (lamp reset), `BCVR`
(force CVR), `BNCV` (force NCV), `BTJ` (daily test).

### The acknowledgement sequence (VERIFIED, §3.3.7)

Two legal cases, and they are *not* the same button action:

1. **Normal service (desserte normale)** — driver presses `BAC` **before** reaching the signal.
   `LGLJM` lights steady. When the restrictive aspect is captured, `LGLJM` goes out and the
   driver must **release** `BAC` within **4 s (+0.2 / −0.8)**. On release `LGLJM` lights steady
   again.
2. **Deferred service (desserte différée)** — driver did nothing before the signal. On capture,
   `LGLJM` **flashes**. The driver must **press and release** `BAC` within **4 s (+0.2 / −0.8)**
   of the capture. `LGLJM` then goes steady.

**Failure:** if there is no action, or only after the 4 s window, `LGLJM` keeps flashing and
**emergency braking is demanded at expiry of the 4 s**.

This is a hold-and-release gesture, not a single tap. Most simulators get this wrong.

### Aspects that only produce a gong (VERIFIED)

`04`, `05`, `14`, `15`, `24`, `25`, `34` → "gong de voie libre" and NCV. No acknowledgement is
required for a green. `02`, `03`, `06` (and `12`, `13`, `16`) → vigilance check + NCV, no speed
restriction.

## A.5 Supervision and intervention

### STOP (VERIFIED)

At an SBG whose code is `00` / `10` / `30` (red), emergency braking is demanded immediately.

### CVR — the 40 km/h cap (VERIFIED, §3.3.6)

- Cap = **40 km/h, tolerance −0 / +8 km/h**, on top of odometric uncertainty of ±7 %.
- If actual speed ≥ 40 (−0/+8) → **immediate emergency braking**, `LCVR` flashing.
- The state is **latched**: return to NCV only after passing an SBG showing a signal open in
  grand mouvement, **or** by pressing `BNCV`.
- `BCVR` re-arms CVR and re-enables crocodile processing.

### Intervention is emergency braking only (VERIFIED)

> "Stop: Freinage d'urgence immédiat en cas de dépassement de signal" — glossary, §5

There is **no service-brake-first stage** anywhere in TBL1+. Braking is demanded by cutting
power to the inverse solenoid valve; onboard processing delay is **≤ 500 ms** (§3.5.4). `LRLM`
flashes while FU is demanded.

This is a real operational difference from ETCS, where a speed-limit overshoot normally gets a
service brake (SBI) first and only a stop target gets the emergency brake. See §B.6.

### What TBL1+ does *not* supervise

Between two equipped signals there is no speed supervision at all. A train can run at any speed
up to line speed and TBL1+ will not react. It is a spot system.

## A.6 Releasing an intervention, and overriding

**VERIFIED** (§3.3.4, §3.5).

- An FU demanded by TBL1+ **cannot be cancelled for 20 s**. During that time `LRLM` flashes and
  pressing `BAC` does nothing; `BNCV` and `BCVR` are inert.
- After 20 s from the FU demand, a full **press-and-release cycle of `BAC`** cancels the FU,
  stops `LRLM` flashing and allows the brake to be released. `BLR` then extinguishes `LRLM`.
- After release the equipment lands in a defined state: **NCV** if the FU came from a missed
  acknowledgement, **CVR** if it came from a red signal or a CVR overspeed.

So the driver-facing sequence is: brake applies hard → wait → acknowledge → release brake →
continue at ≤ 40 km/h (or unrestricted, if the case was "no acknowledgement").

### Temporary disabling (VERIFIED, §3.5.10)

`BFC` disables TBL1+ temporarily. It is **ineffective while `LGLJM` or `LRLM` is flashing**, and
ineffective in double traction / push-pull configurations. It reactivates automatically at the
next information point or after **60 s**, and comes back **in CVR with crocodile processing
enabled**.

### Daily test (VERIFIED, §3.5.11)

`BTJ` starts the daily test. It takes ≤ 15 s; afterwards the driver must press `BAC` within 60 s
or the equipment reports a fault.

## A.7 Zones, borders, identifiers

**VERIFIED** (§2.1, §2.3).

- A **P44 zone** is delimited by `IN_P44` (`44`) and `OUT_P44` (`45`) groups, placed at least
  50 m before the first / next crocodile. Inside a P44 zone **crocodile processing is
  inhibited** — the two systems do not both react.
- At the border, `ON_TBL1+_ZZZ` / `OFF_TBL1+_ZZZ` (`5x`) switch between TBL1+ and plain MEMOR.
- Any P44 received is treated as a zone entry, except `45` and `5x`.
- `NID_C`: **254** = HSL, **253 / 255** = conventional network.
- `NID_STM` for TBL1+ = **28**. `M_VERSION` = `0010000` (v1.0).

## A.8 The STM variant

**VERIFIED** (§3.6, new in Rel 3.4). On an ETCS-fitted train, TBL1+ can run as an **STM under
the EVC**, with the TBL1+ indicators hosted on the ETCS DMI as icons and soft keys. Level
transitions follow the ETCS specifications; P41 and P44 are never in the same balise group.
This is precisely why TBL1+ can stay in service on a network that is otherwise fully ETCS.

## A.9 Official documentation

- **Primary:** `SG_TBL1+_ver_01_03_11_FR_Rel_3.4`, Infrabel, 01/03/2011 — general specification,
  ground and onboard. <https://infrabel.be/sites/default/files/wysiwyg-files/20110301_SG_TBL1%2B_Ver_01_03_11_FR_Rel_3_4_signed.pdf>
- **Dutch twin:** `AS_TBL1+ … NL Ver 3.4` (same content, Dutch terminology).
- **Operating rules:** the spec states repeatedly that regulatory and operational matters are
  dealt with in the **RSEIF** (FR) / **VVESI** (NL). **UNKNOWN:** no public copy of RSEIF/VVESI
  was located. Anything about how SNCB/NMBS instructs drivers in practice beyond the 4 s and
  20 s figures above is therefore unsourced.
- **MEMOR fallback:** *Arrêté ministériel* of **30/07/2010**, referenced by the spec as the
  definition of MEMOR behaviour when TBL1+ is switched off.

## A.10 Coverage and phase-out

**VERIFIED** — Infrabel open data, "number of signals equipped with TBL1+":

| Year | Signals equipped |
|---|---|
| 2009 | 650 |
| 2012 | 3,805 |
| 2015 | 7,573 |
| 2018 | 8,095 |
| 2020 | 9,041 |
| 2022 | 9,757 |
| 2024 | 10,014 |
| 2025 | 10,816 |

<https://opendata.infrabel.be/explore/dataset/evolutie-van-het-aantal-seinen-uitgerust-met-tbl1/>

Note the 2015 target was missed (7,573 vs "all main nodes"); the programme continued to 2025.

**Phase-out status (mixed confidence):**

- **VERIFIED:** since 14/12/2025 the network is fully ETCS-equipped, and the legal regime moves
  to ETCS-only. The rolling-stock deadline was postponed from 14/12/2025 to **12/12/2027**
  (KB 6 Dec 2020, amended; <https://etaamb.openjustice.be/nl/koninklijk-besluit-van-28-november-2023_n2023047761.html>).
- **SECONDARY:** since December 2025 all Eurobalises also carry ETCS information, and on part of
  the network P44/TBL1+ is still transmitted.
  <https://de.wikipedia.org/wiki/Transmission_Balise-Locomotive>
- **SECONDARY:** TBL1 and crocodile are to be removed progressively; TBL1+ is kept because it is
  P44-based and therefore sustainable on ETCS balises.
  <https://ertms.be/members/infrabel-belgium>
- **UNKNOWN:** a published date on which TBL1+ is switched off. Infrabel's forward plan removes
  **lineside signalling** on selected L2 lines after 2028, which would make TBL1+ pointless
  there, but no decommissioning date for the P44 layer was found.

**Practical modelling conclusion:** for a 2026 scenario, TBL1+ and ETCS are *both* present on
the conventional network, and a train can be running under ETCS with TBL1+ as STM underneath.

---

# Part B — ETCS in Belgium

## B.1 Levels deployed, and where

**VERIFIED** — Infrabel's own statement of the mix:

> Infrabel has chosen to implement a combination of ETCS Level 1 Full Supervision, ETCS Level 1
> Limited Supervision and ETCS Level 2 Full Supervision.

<https://infrabel.be/en/project/etcs>

Plus, from Infrabel open data `geo-etcs` (474 records, queried 2026-11-29):
`ETCS L1 FS` 268, `ETCS L2 FS` 145, `ETCS L1 LS` 54, `ETCS 1+2` 4, `TVM-430` 3.
<https://opendata.infrabel.be/explore/dataset/geo-etcs/>

- **ETCS 1+2 FS** — HSL 3 (Liège–German border) and HSL 4 (Antwerp–Dutch border), L2 with L1
  fallback, **without lineside signalling**.
- **TVM-430** — HSL 1, Halle/Lembeek–French border. French system, not ETCS.
- **L1 FS** — Corridor C (Antwerp–Leuven–Namur–Athus), line 10, line 36C/2, Ans–Angleur.
- **L1 LS** — lines converted with the "cheap" variant; Charleroi–Couvin (L132/134) and
  Gavere–Oudenaarde (L86) were the first, end 2020.
- **L2 FS** — the generic design, pilot Deinze–Waregem (L73), then the bulk of the network.

## B.2 Rollout state 2025–2026

**VERIFIED** — completed **14 December 2025**, with the final 87 km Haren–Ottignies:

- 6,399 track-km (≈3,000 route-km) in 13 years
- 2,361 km L2, 2,783 km L1 FS, 1,113 km L1 LS, 142 km L1+2
- 11,144 lineside signals, 48,398 balises, 658 GSM-R masts
- 37 RBCs (Siemens Trainguard 200), 46 interlockings
- cost ≈ €2.8 bn, EU CEF contribution ≈ €100 m
- SPADs 104 (2010) → 51 (2024)
- Belgium is the second country after Luxembourg with nationwide ETCS

Sources: <https://www.railjournal.com/regions/europe/belgium-completes-etcs-rollout>;
Infrabel annual report <https://infrabel.be/sites/default/files/generated/files/report/RAS_2025_Public_FR.pdf>;
ERA/Infrabel presentation 22/04/2026
<https://www.era.europa.eu/sites/default/files/agenda/presentations/3.1%20-%2020260422%20ertms%20infrabel%20approach%20v5%20-%20yves%20werner.pdf>.

**UNCERTAIN (minor discrepancy, worth knowing):** Equans/Siemens state **2,274 km** upgraded with
L2 by their consortium, against Infrabel's 2,361 km L2. The difference is scope: the consortium
figure covers only the Siemens/Equans L2 contract, not L2 delivered by other routes.
<https://www.equans.be/en/newsroom/equans-siemens-mobility-and-infrabel-complete-belgiums-etcs-level-2-rollout>

**What comes next (VERIFIED, IRJ 2026):** migrate L1 LS → L1 FS; digitalise the remaining ~20 %
of relay interlockings; migrate L1 → L2; **L2 without lineside signalling progressively after
2028**; FRMCS from 2032; ATO later.
<https://www.railjournal.com/in_depth/ahead-of-the-etcs-pack>

## B.3 Level 1 — balises, MA, infill, DMI

### L1 FS

**VERIFIED.** Movement authority comes from balise groups read at signals; the driver sees the
full ETCS information on the DMI. Infrabel's L1 FS ESC test description shows the practical
details:

- **Infill is used**, and it is implemented with **packet 136** carrying packets 5, 12, 21 and
  27. A test (ESC_L1FS_8, CR1120) requires that at an IBG the infill packets are **rejected**
  unless P136 is accepted — i.e. Infrabel deliberately does *not* implement CR1120, so that a
  standalone TBL1+ or Baseline-2 onboard does not accept raw infill.
- Overriding a closed signal puts the train in **SR**; passing it without override gives a
  **trip**.
- Crossing a closed *permissive* signal puts the train in **OS** (On Sight), and the next IBG
  can extend the MA.

Source: <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%28TC%2CETCSsys.L1FS%2Cz%29%20ESC%20TST%20DSC%201.2%D1%8FE.pdf>

### L1 LS — the awkward one

**VERIFIED.** Infrabel's public description:

> "the train receives signalling and speed information from beacons placed along the track. The
> information is **not displayed on board** the train. The driver must follow the signals along
> the tracks." — <https://infrabel.be/en/project/etcs>

and, from open data: "The driver does not see this information, he relies on the signalisation
on the train's route but **if he makes a mistake, the system intervenes and brakes the train**."

**But "nothing is displayed" is too strong.** The Infrabel L1 LS ESC test description
(`PSI (TP,ETCSsys.L1LS,z) ESC TST DSC 1.6 E`) requires, as pass/fail criteria:

- **display of the LSSMA at a double-yellow aspect**
- **display of the release speed** during an override
- override of a closed non-permissive signal without the override procedure → **Trip**
- override **with** the procedure → mode **SR**, no trip provided initial speed is below the
  release speed; the train then continues in SR

Source: <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TP%2CETCSsys.L1LS%2Cz%29%20ESC%20TST%20DSC%201.6%20E.pdf>

So the honest model for L1 LS is: a mostly blank DMI that shows the supervision limit only at a
double yellow (where the driver must start braking for the next signal) and shows release speed
during an override. Everything else is lineside signals.

**VERIFIED, important quirk:** CR1338 is deliberately **not** implemented in Infrabel's L1 LS,
so that standalone TBL1+ and Baseline-2 onboard equipment keep working. Do not model CR1338
behaviour on Belgian LS.

### L1 LS and TBL1+ are different systems with a similar feel

Both keep lineside signals and both brake a driver who errs. The difference: LS has an actual
movement authority, a release speed and a trip mode; TBL1+ has a two-digit code and a 40 km/h
latch.

## B.4 Level 2 — RBC, GSM-R, signals, baselines

**VERIFIED.**

- MA is transmitted continuously over **GSM-R** from an **RBC**. Around Ghent up to **8 RBCs**
  interact — relevant if the simulator models RBC handover on the Kortrijk–Gent–Brussels
  corridor.
- **Lineside signals are retained.** Belgium ran "dual signalling" throughout the migration
  (ETCS on top of the existing signalling so that non-ETCS trains could keep running), and the
  L2 pilot line L73 Diksmuide–De Panne was commissioned "with lineside signalling".
  <https://ertms.be/members/infrabel-belgium>; ERA presentation 2026 (slide "Dual signalling").
- **L2 without lineside signalling is a future step, after 2028**, and is the precondition for
  sub-sectioning and capacity gains. <https://www.railjournal.com/in_depth/ahead-of-the-etcs-pack>
- GSM-R covers all lines and supports L2 voice and data.
  Network Statement 2027 §2.3.12:
  <https://infrabel.be/sites/default/files/generated/files/paragraph/NV%202027_20251212.pdf>

### Baselines (VERIFIED, Infrabel NIP ERTMS 2024 and Infrabel ESC documents)

| Where | Set of specifications | SRS | Notes |
|---|---|---|---|
| L1 FS | Set of Spec #1 | 2.3.0d | System_Version 1.1; trackside compatible with onboard 2.2.2 Corridor 2007, 2.3.0d, 3.4.0, 3.6.0 |
| L1 LS | Set of Spec #3 | 3.4.0 | System_Version 2.0; compatible with onboard B3 3.4.0 and 3.6.0 |
| L2 conventional | Set of Spec 2 | **B3 MR1** (3.4.0 family) | trackside System_Version 1.0, upgrade planned |
| L2 HSL (3 & 4) | Corridor 2007 v2 | 2.2.2 | + CR748 / CR770 |
| TVM-430 (HSL 1) | — | — | French system |

Note the trap: the **conventional L2** is *not* Baseline 2. The Infrabel L2 ESC test description
states "set of specifications 2, B3 MR1", i.e. SRS 3.4.0, with Baseline-2 functions for
compatibility. The HSL L2 (Corridor 2007, SRS 2.2.2) is the genuinely old one.
<https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TC%2CETCSsys.L2%2Cz%29%20ESC%20TST%20DSC%201.3%20E.pdf>

## B.5 Belgian DMI

**VERIFIED (limited):** the DMI is the standardised ETCS DMI; Infrabel's ESC test `ESC_ALL_1`
("Driving ergonomics in nominal conditions") defines **no scenario** — the tester simply
observes the system throughout the campaign while the driver acts normally. No Belgian layout
drawing, and no national deviation, is published in the documents found.
<https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TC%2CETCSsys%2Cz%29%20ESC%20TST%20DSC%201.2%20E_0.pdf>

**VERIFIED, Belgian-specific:** when TBL1+ runs as an STM, its indicators (the lamps and the
`BAC`/`BNCV`/`BCVR` functions) may be presented as **icons and soft keys on the ETCS DMI**
instead of separate physical lamps. §3.6 of the TBL1+ spec. This is the one place where the
Belgian cab genuinely differs.

**UNKNOWN:** which speed dial, planning area, supervision indicator arrangement or colour
scheme SNCB's fleet actually uses, and whether any T1 (train category) display convention is
national. Do not invent a Belgian DMI skin; model the standard ETCS DMI and mark the TBL1+
overlay as an STM layer.

## B.6 Kortrijk – Gent – Brussels (lines 75 and 50)

Queried directly from Infrabel open data `geo-etcs` (2026-11-29), by geometry, per track:

| Line | Track | Level | Longitude span | Section |
|---|---|---|---|---|
| 75 | 1 & 2 | **ETCS L1 FS** | 3.196 → 3.297 | Kortrijk – Deinze area |
| 75 | 1 & 2 | **ETCS L2 FS** | 3.297 → 3.705 | Deinze – Gent (incl. Gent approach) |
| 50 | 1 & 2 | **ETCS L2 FS** | 3.705 → 4.272 | Gent – Brussels (west of Jette) |
| 50 | 1 & 2 | **ETCS L1 FS** | 4.272 → 4.366 | Jette – Bockstael, Brussels approach |

**Conclusion:** the corridor is **predominantly L2 FS**, with **L1 FS on the two end sections**
(Kortrijk–Deinze and the last few km into Brussels). So a simulator running Kortrijk→Brussels
must model **two level transitions per direction**: L1 FS → L2 FS leaving Kortrijk, and L2 FS →
L1 FS on the Brussels approach.

Two cautions:
- These are the segment geometries in the dataset, not official transition boards. The exact
  transition balise is at the boundary of the recorded segments; treat the longitude as
  accurate to a few hundred metres.
- `geo-etcs` records the *current* deployment. If the simulator is set in an earlier year, this
  table does not apply.

## B.7 Braking curves

### Vocabulary (VERIFIED, Infrabel national requirements §3)

- **Indication** — the point at which the EVC *tells* the driver to brake. This is the curve the
  driver sees, and it is the curve Infrabel dimensions the MA against.
- **SBI** — Service Brake Intervention. The EVC applies the service brake.
- **EBI** — Emergency Brake Intervention. The EVC applies the emergency brake.
- **Permitted speed** — the current ceiling (line speed, restriction, release speed).
- **Target speed** — the speed the train must be at, at a defined target location (typically 0 at
  the end of the MA).

### Baseline 2 vs Baseline 3 (VERIFIED, same document §4)

> "En Baseline 2 (également connue sous le nom de ETCS version « 2.3.0d »), les courbes de
> freinages ne sont pas complètement définies. En absence de règles au niveau Européen, des
> exigences nationales sont définies…"

In Baseline 3 the curves are defined in the SRS from train data, static speed profile, gradient
profile, safety margins and national values. Infrabel supplies the correction factors
(Kr, Kv, Kt) for "Lambda" trains and the national values for "Gamma" trains. A Baseline-2
infrastructure can still send Baseline-3 curve parameters via **packet 203**.

### Infrabel's own requirements (VERIFIED, v1.2, 26/03/2018)

<https://infrabel.be/sites/default/files/wysiwyg-files/exigences_nationales_dinfrabel_pour_les_courbes_de_freinage_etcs_full_supervision_du_reseau_conventionnel_-_1.2_f.pdf>

- **Emergency deceleration margin:** `a_safe_EB ≤ 0.87 × a_nom_EB`, i.e. at least a 13 % margin,
  and this applies even with zero speed and position uncertainty.
- **Brake build-up time:** not less than UIC 544-1 Annex E, or SRS ch. 3 A.3.8.
- **Adhesion:** the curve must be safe for an initial adhesion ≥ **0.08** over the whole stopping
  distance. Below 0.08 is the railway undertaking's problem, not the infrastructure's.
- **Gradient:** must be taken into account; simplifying a gradient profile must never produce a
  jump to a lower permitted speed (that would cause a spurious brake demand).
- **Speed uncertainty:** must be included in the EBI calculation.
- **Maximum Indication distances** (no SBI, no gradient, no odometry error, no traction
  acceleration, tachometry error at the Subset-041 maximum):

  | Line speed | Train / brake regime | Max Indication distance |
  |---|---|---|
  | 40 | HKM, G | 660 m |
  | 50 | HKM, G | 870 m |
  | 60 | HKM, G | 1,100 m |
  | 70 | HKM, G | 1,360 m |
  | 80 | HKM, G | 1,630 m |
  | 90 | HKM, G | 1,760 m |
  | 100 | HKM, G | 2,040 m |
  | 100 | HKM, P | 1,880 m |
  | 120 | HKM, P | 2,300 m |
  | 120 | HKV, P | 1,550 m |
  | 130 | HKV, P | 1,740 m |
  | 140 | HKV, P | 2,000 m |
  | 160 | HKV, P | 2,490 m |
  | 200 | HKV, P | 3,770 m |

  (HKM = freight, HKV = passenger, G/P = freight/passenger brake regime.)

### National values that change the feel (VERIFIED, §8)

| Parameter | Value | Effect |
|---|---|---|
| `Q_NVSBTSMPERM` | **No** | Service brake is **not** permitted in target-speed monitoring |
| `Q_NVGUIPERM` | **Yes** (conditional) | Guidance curve may be used, only if the Indication distance does not exceed the worst-case reference |
| `Q_NVSBFBPERM` | No | No service-brake feedback |
| `Q_NVINHSMICPERM` | No | Speed-measurement inaccuracy compensation may not be inhibited |
| `Q_NVEMRRLS` | revoke when the permitted-speed limit is no longer exceeded | Emergency brake is released as soon as the overspeed is gone (Baseline-2 behaviour kept) |
| `Q_NVDRIVER_ADHES` | No | Driver cannot modify the adhesion factor |
| `M_NVEBCL` | 1E-07 | Confidence level for dry-rail emergency deceleration |
| `M_NVAVADH` | 0 | No weighting of available adhesion |
| `M_NVKRINT` | 0.8 / 0.85 / 0.9 / 1.0 at 0 / 150 / 300 / 600 m | Integrated Kr correction |
| `M_NVKVINT` | 0.86 → 0.96 → 0.66 across the A_NVP12/A_NVP23 breakpoints (0.85 / 1.35 m/s²) | Integrated Kv correction |

**INFERRED consequence for gameplay:** because `Q_NVSBTSMPERM = No`, the approach to a **stop
target** ends in an **emergency** brake, not a service brake. SBI still exists for
permitted-speed supervision (the Indication table is explicitly computed "in the absence of
SBI"), so a speed-limit overshoot gets a service brake. Do not apply "SBI first, then EBI" to a
red signal.

### Two known imperfections

**VERIFIED** (Infrabel HSL braking-curve requirements note):

- **On the Infrabel network the MA is dimensioned on the Indication curve**, not on the EBI
  curve.
- **SRS 3.4.0** has a known imperfection in which **Pre-Indication** can appear before the MA
  refresh, showing unnecessary information. **SRS 3.6.0** removes Pre-Indication.

The national braking-curve documents are listed on
<https://infrabel.be/en/railwayundertakings> (conventional FS 1.2, HSL FS 1.2, conventional LS
1.1, HSL Baseline 2 1.1).

---

# 3. What simulators commonly get wrong

Ordered roughly by how badly each one misleads a player.

1. **Inventing a "TBL1+ braking curve".** There is none. TBL1+ has a step function: unrestricted
   → 40 km/h → stop. Any curve drawn on a TBL1+ HUD is fiction. (§A.3, §A.5)
2. **Making TBL1+ apply a service brake first.** It only ever demands *freinage d'urgence*. The
   red lamp flashes, the brake goes to full, and there is no intermediate stage. (§A.5)
3. **Treating the 40 km/h check as continuous supervision.** It is a spot check at the IBG
   (300 m out) plus a latched state; between signals TBL1+ supervises nothing. (§A.2, §A.5)
4. **A single press of `BAC`.** The normal case is *press before the signal, release within 4 s
   after capture*; the deferred case is *press and release within 4 s of capture*. A tap that
   does not release in time still gives emergency braking. (§A.4)
5. **Letting the driver release the emergency brake immediately.** There is a hard **20 s**
   lockout, and `BNCV`/`BCVR` are inert during it. (§A.6)
6. **Forgetting the CVR latch.** After a CVR event the train stays at 40 km/h until it passes a
   signal open in grand mouvement or the driver presses `BNCV` — not when the speed drops. (§A.5)
7. **Showing a target speed or distance-to-go on a TBL1+ cab.** Nothing of the sort is
   transmitted. Only a lamp state and a gong. (§A.3)
8. **Confusing TBL1+ with ETCS L1 LS.** Similar driver experience, completely different data:
   LS has an MA, a release speed, trip mode and LSSMA; TBL1+ has a two-digit code. (§B.3)
9. **Assuming L1 LS shows nothing at all.** It shows LSSMA at a double yellow and the release
   speed during an override. (§B.3)
10. **Assuming L2 means the signals are gone.** On the Belgian conventional network they are
    still there — dual signalling — and will be until after 2028. (§B.4)
11. **Assuming L2 means no balises.** Balises remain for position reference, level transitions,
    and in L2 areas with L1 fallback. (§B.1, §B.4)
12. **Assuming every overspeed is an emergency brake.** In Belgium a permitted-speed overshoot
    is an SBI; a stop target is an EBI. (§B.7)
13. **Assuming "ETCS mandatory from 14/12/2025" switched TBL1+ off.** The date is about rolling
    stock, was moved to **12/12/2027**, and P44 is still transmitted on part of the network.
    (§A.10)
14. **Assuming the conventional L2 is Baseline 2.** It is B3 MR1 / SRS 3.4.0. Only HSL L2 is
    Corridor 2007 / 2.2.2. (§B.4)
15. **Painting a Belgian DMI skin.** No Belgian-specific layout is published; `ESC_ALL_1`
    verifies ergonomics without prescribing a layout. The one genuinely Belgian element is the
    TBL1+ STM icon/soft-key overlay. (§B.5)

---

# 4. Source list

Primary (read in full):

1. Infrabel, *Spécification Générale TBL1+*, `SG_TBL1+_ver_01_03_11_FR_Rel_3.4`, 01/03/2011.
   <https://infrabel.be/sites/default/files/wysiwyg-files/20110301_SG_TBL1%2B_Ver_01_03_11_FR_Rel_3_4_signed.pdf>
2. Infrabel, *Exigences Nationales — Courbes de freinage ETCS Full Supervision du réseau
   conventionnel*, v1.2, 26/03/2018.
   <https://infrabel.be/sites/default/files/wysiwyg-files/exigences_nationales_dinfrabel_pour_les_courbes_de_freinage_etcs_full_supervision_du_reseau_conventionnel_-_1.2_f.pdf>
3. Infrabel, `PSI (TP,ETCSsys.L1LS,z) ESC TST DSC 1.6 E` — L1 LS system compatibility tests.
   <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TP%2CETCSsys.L1LS%2Cz%29%20ESC%20TST%20DSC%201.6%20E.pdf>
4. Infrabel, `PSI (TC,ETCSsys.L2,z) ESC TST DSC 1.3 E` — L2 conventional tests.
   <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TC%2CETCSsys.L2%2Cz%29%20ESC%20TST%20DSC%201.3%20E.pdf>
5. Infrabel, `PSI (TC,ETCSsys,z) ESC TST DSC 1.2 E` — all-types tests (ESC_ALL_1/2).
   <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%20%28TC%2CETCSsys%2Cz%29%20ESC%20TST%20DSC%201.2%20E_0.pdf>
6. Infrabel, `PSI (TC,ETCSsys.L1FS,z) ESC TST DSC 1.2 E` — L1 FS tests.
   <https://infrabel.be/sites/default/files/wysiwyg-files/PSI%28TC%2CETCSsys.L1FS%2Cz%29%20ESC%20TST%20DSC%201.2%D1%8FE.pdf>
7. Infrabel, *Network Statement 2027*, §2.3.12.
   <https://infrabel.be/sites/default/files/generated/files/paragraph/NV%202027_20251212.pdf>
8. Infrabel, *Rapport Annuel Sécurité 2025*.
   <https://infrabel.be/sites/default/files/generated/files/report/RAS_2025_Public_FR.pdf>

Open data (queried live):

9. `geo-etcs` — ETCS level per line/track.
   <https://opendata.infrabel.be/explore/dataset/geo-etcs/>
10. `evolutie-van-het-aantal-seinen-uitgerust-met-tbl1` — TBL1+ signal counts.
    <https://opendata.infrabel.be/explore/dataset/evolutie-van-het-aantal-seinen-uitgerust-met-tbl1/>
11. `automatische-beveiligingssytemen` — one-line descriptions of Memor/TBL1/TBL1+.
    <https://opendata.infrabel.be/explore/dataset/automatische-beveiligingssytemen/>

Official pages and presentations:

12. Infrabel, *ETCS* project page. <https://infrabel.be/en/project/etcs>
13. Infrabel, *Railway undertakings* (national braking-curve document index).
    <https://infrabel.be/en/railwayundertakings>
14. ERA / Infrabel, *ERTMS rollout — The Belgian approach*, Y. Werner, 22/04/2026.
    <https://www.era.europa.eu/sites/default/files/agenda/presentations/3.1%20-%2020260422%20ertms%20infrabel%20approach%20v5%20-%20yves%20werner.pdf>
15. ERA / Infrabel, *Challenges in implementing ETCS Level 2 with existing lineside signalling*,
    Y. Werner, 16/10/2019.
    <http://era.europa.eu/system/files/2022-11/1-5a_yves_werner_belgium_case_study_infrabel_16102019_en.pdf>
16. ERTMS/EEIG, *Infrabel — Belgium* (per-line commissioning table).
    <https://ertms.be/members/infrabel-belgium>

Secondary:

17. *International Railway Journal*, "Belgium completes ETCS rollout", Dec 2025.
    <https://www.railjournal.com/regions/europe/belgium-completes-etcs-rollout>
18. *International Railway Journal*, "Ahead of the ETCS pack", 2026.
    <https://www.railjournal.com/in_depth/ahead-of-the-etcs-pack>
19. Equans / Siemens Mobility press release, 15/12/2025.
    <https://www.equans.be/en/newsroom/equans-siemens-mobility-and-infrabel-complete-belgiums-etcs-level-2-rollout>
20. KB 28/11/2023 amending the KB of 06/12/2020.
    <https://etaamb.openjustice.be/nl/koninklijk-besluit-van-28-november-2023_n2023047761.html>
21. nl.wikipedia, *TBL 1+*. <https://nl.wikipedia.org/wiki/TBL_1%2B>
22. de.wikipedia, *Transmission Balise-Locomotive*.
    <https://de.wikipedia.org/wiki/Transmission_Balise-Locomotive>

---

# 5. Open questions

Recorded so nobody re-derives them from scratch, and so the simulator does not quietly fill them
in.

- **RSEIF / VVESI** — the operating rulebooks the TBL1+ spec defers to. Not found publicly.
  Anything beyond the 4 s / 20 s / 60 s figures is unsourced.
- **TBL1+ decommissioning date** — none published.
- **Belgian DMI layout** — none published; `ESC_ALL_1` prescribes no layout.
- **TBL1+ per-line equipment list** — only national counts and the zone logic are known;
  `geo-etcs` has no TBL1+ layer.
- **LS signal-aspect encoding** — the L1 LS ESC tests show an MA, a release speed and LSSMA
  behaviour, but the packet-level encoding of the aspect (P41 vs national encoding) was not
  confirmed.
- **"ETCS stop" / UES wording** — the exact Belgian cab text for an ETCS trip was not found.
- **First TBL1+ line and 2005–2009 history** — only "since 2005" from ERTMS/EEIG.
