# DTI-ALPS Analysis Pipeline

This repository contains a complete BASH pipeline for calculating the DTI-ALPS (Diffusion Tensor Image Analysis along the Perivascular Space) index, an imaging biomarker for assessing glymphatic system function.

## Overview

The ALPS index is calculated using the following formula:
ALPS = mean(Dxx_projection, Dxx_association) / mean(Dyy_projection, Dzz_association)
Where:
- **Dxx**: Diffusivity in the left-right direction
- **Dyy**: Diffusivity in the anterior-posterior direction
- **Dzz**: Diffusivity in the superior-inferior direction
- **Projection fibers**: Superior corona radiata
- **Association fibers**: Superior longitudinal fasciculus

## Dependencies

Install the following software before running the pipeline:

| Software | Version | Purpose |
|----------|---------|---------|
| [FSL](https://fsl.fmrib.ox.ac.uk/fsl/fslwiki/) | 6.0.3+ | DTI fitting, brain extraction, registration |
| [MRtrix3](https://www.mrtrix.org/) | 3.0+ | DWI denoising, Gibbs ringing removal |
| [ANTs](https://antsp.org/) | 2.3+ | Bias field correction (optional) |
| [dcm2niix](https://github.com/rordenlab/dcm2niix) | Latest | DICOM to NIfTI conversion (if needed) |

### Installation (Ubuntu/Debian)

```bash
# Install FSL
sudo apt-get install fsl

# Install MRtrix3
sudo apt-get install mrtrix3

# Install ANTs
sudo apt-get install ants

# Install dcm2niix
sudo apt-get install dcm2niix

## PVS Segmentation Pipeline

### Overview

This pipeline automatically segments perivascular spaces (PVS) from T1-weighted images using Frangi vesselness filtering, based on the methodology described by Sepehrband et al.

### Dependencies for PVS

In addition to the dependencies listed above, PVS segmentation requires:

| Software | Version | Purpose |
|----------|---------|---------|
| [FreeSurfer](https://surfer.nmr.mgh.harvard.edu/) | 7.1.1+ | Brain structure segmentation |
| [QIT](https://cabeen.io/qitwiki) | Latest | Frangi vesselness filtering |

### PVS Input Files

| File | Description |
|------|-------------|
| T1-weighted image | Preprocessed T1 image (bias corrected, denoised) |
| Brain mask | Binary mask of brain tissue |
| FreeSurfer aseg.mgz | Output from FreeSurfer recon-all |
| White matter mask | Binary mask of white matter |
| WMH mask | White matter hyperintensity mask (optional) |

### Run PVS Pipeline

```bash
./run_pvs_pipeline.sh sub-001 01 T1w_preproc.nii.gz brain_mask.nii.gz aseg.mgz wm_mask.nii.gz wmh_mask.nii.gz ./pvs_output