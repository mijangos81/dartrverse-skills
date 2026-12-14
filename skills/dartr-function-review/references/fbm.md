# File-backed genotypes (FBM): review reference

How to apply rule DAT6. Read this file in Phase A whenever the function
accepts SNP data. The helpers below are exported by dartR.base from
version 1.3.0; the full record of how the suite was converted is
`function-review/fbm-step3-status.md` on `dev` of dartR.base.

## What a file-backed object is

A dartR object holds its genotypes either in memory, in the genlight's
packed `@gen` slot, or in a file on disk: a bigstatsr `FBM.code256` matrix
in the `@fbm` slot, one byte per genotype, stored locus by locus. In a
file-backed object `@gen` is empty, so code that reads `@gen` directly, or
an adegenet function that does, sees no genotypes.

- `utils.fbm.has(x)` is TRUE for a file-backed object.
- `gl.gen2fbm(x)` converts to file-backed, `gl.fbm2gen(x)` converts back.
  Both work block by block.
- Only diploid SNP data can be file-backed: `gl.gen2fbm()` refuses
  SilicoDArT and ploidy above 2. A function that accepts only SilicoDArT
  needs no file-backed path; DAT6 is then "not applicable" in Coverage.
- The genlight is the storage and exchange format, and the FBM is only the
  working copy: `gl.save()` converts to a genlight before saving, and
  `gl.load(fbm = TRUE)` and the readers' `fbm = TRUE` convert back.
  Temporary backing files are deleted automatically. New code must not
  save, return or pass on an FBM object as a file format.

## What to look for

Each of these, on a file-backed object, decodes the whole genotype matrix
(4 bytes per genotype as integers, 8 as doubles; 2,000 individuals x
200,000 loci is 1.6 to 3.2 GB) or copies the data:

- `as.matrix(x)`, `t(as.matrix(x))`, `as(x, "matrix")`;
- `seppop(x)` followed by `as.matrix()` on each population (`seppop()`
  works on a file-backed object, but copies every population into a new
  backing file);
- `gl.fbm2gen(x)` inside an analysis function;
- `adegenet::glSum()` / `adegenet::glMean()` (use the FBM-aware
  `dartR.base::glSum()` / `glMean()`; `glNA()` is FBM-aware too);
  `x@gen` read directly;
- `x[, idx]` or `x[i, ]` inside a loop over blocks: each subset copies
  the selected genotypes into a new backing file and subsets all the
  metadata. Read blocks with the helpers below instead.

Each is a DAT6 finding when a helper below gives the same result without
the full decode. Severity: a file-backed object that makes the function
fail or return a different result is HIGH; a silent full decode is
MEDIUM. When the algorithm needs the whole matrix (an external
routine such as `prcomp()`, `dapc()` or a C++ engine), the finding is the
*silent* decode: the fix is `utils.fbm.decode()`, which states the memory
needed and stops above a limit.

## Which helper replaces the decode

| What the code computes | Helper (prefix `dartR.base::` outside dartR.base) | Note |
|---|---|---|
| One value per locus, e.g. `colMeans(m, na.rm = TRUE)` | `utils.fbm.colwise(x, FUN, rows = NULL)` | Same value as `FUN(as.matrix(x)[rows, ])`. FUN may return a matrix with one column per locus |
| Per-block results the caller combines (lists, counts to add) | `utils.fbm.colblocks(x, FUN, rows = NULL)` | Returns the list of per-block results, in locus order |
| Per-individual sums over loci, e.g. `rowSums(is.na(m))` | `utils.fbm.rowwise(x, FUN)` | Sums only. For a mean of counts, follow with `utils.fbm.count.mean()` |
| A mean of counts: call rate, heterozygosity per individual | `utils.fbm.count.mean(num, den)` | `den` may be one number (recycled). A plain `num / den` differs from `rowMeans()` / `mean()` in the last digit for about 1 count in 6,000 once `den` exceeds 2,048 |
| One population | `rows = which(pop(x) == p)` in the helpers above | Replaces `seppop()` copies |
| A few individuals, or selected loci | `utils.fbm.reader(x)` returns `function(rows, cols)`; loop with `utils.fbm.blocks(x)` | Reading one individual reads the whole file (stored by locus): read few rows |
| Pairwise comparisons: distances, shared loci, replicates | `utils.fbm.pair.counts(x)` | Per pair: loci scored in both, and loci differing by 1 and by 2 allele copies |
| Genomic relationship matrix | `utils.fbm.grm(x)`, `utils.fbm.amat(x)` | `rrBLUP::A.mat` default, in two passes |
| PCA or PCoA of individuals | `gl.pcoa(x)` | Has a file-backed path: computed from the backing file, missing genotypes imputed on a copy |
| The whole matrix is unavoidable | `utils.fbm.decode(x, what = funname, bytes = 8, copies = 1, verbose = verbose)` | `as.matrix(x)` for gen-backed objects. For file-backed objects estimates `copies * bytes * nInd * nLoc`, prints it at verbose >= 2 and stops above `getOption("dartR_fbm_max_decode_gb", 4)` GB. `what` is the calling function's name, used in both messages; `copies` is how many matrices of that size the function holds at once |

Every helper also accepts an in-memory object, which it decodes once, so
the proposed code needs no `utils.fbm.has()` branch. `FUN` receives an
integer matrix of individuals by loci with the dimnames `as.matrix()`
gives, and the results keep locus or individual names.

When only one part of a function needs the whole matrix (a PCA, an
external engine), confine `utils.fbm.decode()` to that part and compute
the other outputs with the block helpers, as `gl.relatedness()`
(dartR.captive) does for its pre-filters.

Proposed changes keep the function's own per-locus or per-individual
expression and apply it to blocks, so results are identical by
construction. A rederived formula is a numerical change (API1), not a
DAT6 fix. Downstream packages call the helpers with `dartR.base::`, never
`:::` or a local copy, and need `dartR.base (>= 1.3.0)` in DESCRIPTION
(a dependency change: confirm with the team).

Examples of a function that accepts SNP data convert their data when
`options(dartR_fbm = TRUE)` is set, so the FBM-examples workflow runs
them file-backed:
`if (isTRUE(getOption("dartR_fbm"))) testset.gl <- gl.gen2fbm(testset.gl)`.
A missing line is a LOW DAT6 finding.

## Fixture and test

Build both storage types from one small object with the missing-data
cases that break block code, and compare value and console output:

```r
fbm_pair <- function() {
  x <- gl.compliance.check(testset.gl[1:30, 1:60], verbose = 0)
  m <- as.matrix(x)
  m[, 5] <- NA                               # an all-NA locus
  m[, 6] <- 0L                               # a monomorphic locus
  m[pop(x) == levels(pop(x))[1], 7] <- NA    # all-NA in one population
  m[2, 20:40] <- NA                          # a poorly scored individual
  x@gen <- new("genlight", m, ploidy = ploidy(x))@gen
  x <- gl.recalc.metrics(x, verbose = 0)
  list(x = x, f = suppressWarnings(gl.gen2fbm(x, verbose = 0)))
}

test_that("gl.foo gives identical results for gen and FBM", {
  skip_if_not_installed("bigstatsr")
  old <- options(bigstatsr.block.sizeGB = getOption("bigstatsr.block.sizeGB"))
  on.exit(options(old), add = TRUE)
  xs <- fbm_pair()
  for (bs in c(1, 1e-6)) {                   # 1e-6: one locus per block
    options(bigstatsr.block.sizeGB = bs)
    g_out <- utils::capture.output(g <- gl.foo(xs$x, verbose = 3))
    f_out <- utils::capture.output(f <- gl.foo(xs$f, verbose = 3))
    expect_identical(f, g)
    expect_identical(f_out, g_out)
  }
})

test_that("gl.foo never decodes the whole FBM", {
  skip_if_not_installed("bigstatsr")
  xs <- fbm_pair()
  local_mocked_bindings(
    .fbm_as_matrix = function(x) stop("the whole FBM was decoded"),
    .package = "dartR.base"                  # omit inside dartR.base
  )
  expect_no_error(utils::capture.output(gl.foo(xs$f, verbose = 0)))
})
```

- The one-locus block size catches code that is right only when all loci
  fit in one block.
- Leave out the "never decodes" test for a function that decodes through
  `utils.fbm.decode()` by design; test its error instead, with
  `options(dartR_fbm_max_decode_gb = 1e-9)`. At verbose >= 2 the FBM call
  prints one extra line, "... needs the whole genotype matrix in memory:
  decoding ...", so compare console output without it:
  `expect_identical(f_out[!grepl("needs the whole genotype matrix", f_out)], g_out)`.
- If the function fails on `fbm_pair()` in both storage types, that
  failure is a separate finding, not a DAT6 one. Drop the case that
  triggers it from the fixture for the DAT6 test, and say so in Coverage.
- If the function draws random numbers, call `set.seed()` before each of
  the two calls.
- Compare a returned genlight through `as.matrix()`, `indNames()`,
  `locNames()` and `@other$loc.metrics`, not with `expect_identical()` on
  the object: the slots differ by design.
- In a test that uses `local_mocked_bindings()`, every `on.exit()` needs
  `add = TRUE`, or the mock leaks into later test files.
- Mark the file `skip_on_cran()` when it takes more than a few seconds.

## Traps already found

- `bigstatsr::big_apply()` splits the vector passed as `ind` (by default
  the columns). Passing the rows there, with all loci as an extra
  argument, makes each block a set of individuals by every locus, so the
  whole matrix is decoded anyway.
- `bigsnpr::snp_fastImputeSimple()` writes into the backing file it is
  given, so on a dartR object's FBM it changes the user's data. Copy the
  FBM first (`utils.fbm.copy()`).
- `bigsnpr::snp_fst()` uses expected (HWE) heterozygosity, so it does not
  reproduce dartR's Weir and Cockerham Fst; `gl.fst.pop()` does.
- Functions run on parallel workers load the installed package: they must
  not call internal functions added in the same change.
- `colMeans()`, `rowMeans()` and `mean()` divide in long double; see
  `utils.fbm.count.mean()` above.
