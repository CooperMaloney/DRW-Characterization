# DRW-Characterization
Code from Brooks lab for characterizing a watershed
## Python environment setup on CHPC

These steps reproduce the Python environment used by the notebooks in `scripts/python/`.

### First-time setup

From the repository root on CHPC, load Miniforge and create the environment defined in `environment.yml`:

```bash
module load miniforge3/25.11.0
mamba env create -f environment.yml
```

This creates the Conda environment named `drw` with the required Python and geospatial packages.

### Activate the environment

Each time you open a new CHPC terminal, load Miniforge and activate the environment before running Python, Jupyter notebooks, or project scripts:

```bash
module load miniforge3/25.11.0
conda activate drw
```

The terminal prompt should begin with `(drw)` after activation.

### Verify the environment

Run the following command to confirm that the main Python packages load successfully:

```bash
python -c "import geopandas, xarray; print('DRW environment is ready')"
```

### Notes

- Use `mamba` to create or update environments because it resolves packages quickly.
- Use `conda activate drw` to enter the existing environment.
- Run computationally intensive notebooks on a CHPC compute node rather than a login node.