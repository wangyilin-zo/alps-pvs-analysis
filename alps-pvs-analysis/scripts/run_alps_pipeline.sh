#!/bin/bash
# ============================================================
# DTI-ALPS Analysis Pipeline
# Dependencies: FSL, MRtrix3, ANTs, dcm2niix
# ============================================================

# Exit on error
set -e

# ============================================================
# User Configuration (modify as needed)
# ============================================================

# Input files
DWI_NIFTI=$1          # 4D DWI NIfTI file
BVEC_FILE=$2          # bvec file
BVAL_FILE=$3          # bval file
T1_NIFTI=$4           # T1 structural image
OUTPUT_DIR=$5         # Output directory

# Check input arguments
if [ $# -ne 5 ]; then
    echo "Usage: $0 <dwi.nii.gz> <dwi.bvec> <dwi.bval> <T1.nii.gz> <output_dir>"
    echo "Example: $0 sub-01_dwi.nii.gz sub-01_dwi.bvec sub-01_dwi.bval sub-01_T1w.nii.gz ./output"
    exit 1
fi

# Create output directory
mkdir -p $OUTPUT_DIR

echo "=========================================="
echo "Processing: $(basename $DWI_NIFTI)"
echo "Output directory: $OUTPUT_DIR"
echo "=========================================="

# ============================================================
# Step 1: Extract b0 image
# ============================================================
echo "Step 1: Extracting b0 image..."

fslroi $DWI_NIFTI $OUTPUT_DIR/b0_raw.nii.gz 0 1

# ============================================================
# Step 2: Brain extraction (skull removal)
# ============================================================
echo "Step 2: Brain extraction..."

bet $OUTPUT_DIR/b0_raw.nii.gz $OUTPUT_DIR/brain_mask -m

# ============================================================
# Step 3: Preprocessing (denoising, Gibbs ringing removal)
# ============================================================
echo "Step 3: Preprocessing..."

# Copy raw data to output directory
cp $DWI_NIFTI $OUTPUT_DIR/dwi_raw.nii.gz
cp $BVEC_FILE $OUTPUT_DIR/dwi_raw.bvec
cp $BVAL_FILE $OUTPUT_DIR/dwi_raw.bval

# PCA denoising (MRtrix3)
dwidenoise $OUTPUT_DIR/dwi_raw.nii.gz $OUTPUT_DIR/dwi_denoised.nii.gz -noise $OUTPUT_DIR/noise.nii.gz

# Gibbs ringing removal
mrdegibbs $OUTPUT_DIR/dwi_denoised.nii.gz $OUTPUT_DIR/dwi_unring.nii.gz

# Final preprocessed DWI
DWI_PREPROC=$OUTPUT_DIR/dwi_unring.nii.gz

# ============================================================
# Step 4: Tensor fitting (dtifit)
# ============================================================
echo "Step 4: Tensor fitting..."

dtifit -k $DWI_PREPROC \
       -o $OUTPUT_DIR/dti \
       -m $OUTPUT_DIR/brain_mask.nii.gz \
       -b $OUTPUT_DIR/dwi_raw.bval \
       -r $OUTPUT_DIR/dwi_raw.bvec

# ============================================================
# Step 5: ROI registration
# ============================================================
echo "Step 5: ROI registration..."

# Register FA to T1 space
flirt -in $OUTPUT_DIR/dti_FA.nii.gz \
      -ref $T1_NIFTI \
      -out $OUTPUT_DIR/FA_in_T1.nii.gz \
      -omat $OUTPUT_DIR/dwi2t1.mat

# Register T1 to MNI standard space
flirt -in $T1_NIFTI \
      -ref $FSLDIR/data/standard/MNI152_T1_2mm.nii.gz \
      -out $OUTPUT_DIR/T1_in_MNI.nii.gz \
      -omat $OUTPUT_DIR/t12mni.mat

# Transform ROIs from MNI to DWI space
# Assumes ROI files are in ./atlas/ directory
for roi in pro_L pro_R ass_L ass_R; do
    # MNI -> T1
    flirt -in ./atlas/${roi}_2mm_peri.nii.gz \
          -ref $T1_NIFTI \
          -out $OUTPUT_DIR/${roi}_in_T1.nii.gz \
          -init $OUTPUT_DIR/t12mni.mat \
          -applyxfm
    
    # T1 -> DWI
    flirt -in $OUTPUT_DIR/${roi}_in_T1.nii.gz \
          -ref $OUTPUT_DIR/dti_FA.nii.gz \
          -out $OUTPUT_DIR/${roi}_in_dwi.nii.gz \
          -init $OUTPUT_DIR/dwi2t1.mat \
          -applyxfm
done

# ============================================================
# Step 6: ALPS index calculation
# ============================================================
echo "Step 6: Calculating ALPS index..."

# Extract mean diffusivity values from each ROI
# Note: dti_V1, dti_V2, dti_V3 correspond to eigenvectors
# For Dxx/Dyy/Dzz, adjust based on your dtifit output

x_proj_L=$(fslstats -K $OUTPUT_DIR/pro_L_in_dwi.nii.gz $OUTPUT_DIR/dti_V1.nii.gz -M)
x_assoc_L=$(fslstats -K $OUTPUT_DIR/ass_L_in_dwi.nii.gz $OUTPUT_DIR/dti_V1.nii.gz -M)
y_proj_L=$(fslstats -K $OUTPUT_DIR/pro_L_in_dwi.nii.gz $OUTPUT_DIR/dti_V2.nii.gz -M)
z_assoc_L=$(fslstats -K $OUTPUT_DIR/ass_L_in_dwi.nii.gz $OUTPUT_DIR/dti_V3.nii.gz -M)

x_proj_R=$(fslstats -K $OUTPUT_DIR/pro_R_in_dwi.nii.gz $OUTPUT_DIR/dti_V1.nii.gz -M)
x_assoc_R=$(fslstats -K $OUTPUT_DIR/ass_R_in_dwi.nii.gz $OUTPUT_DIR/dti_V1.nii.gz -M)
y_proj_R=$(fslstats -K $OUTPUT_DIR/pro_R_in_dwi.nii.gz $OUTPUT_DIR/dti_V2.nii.gz -M)
z_assoc_R=$(fslstats -K $OUTPUT_DIR/ass_R_in_dwi.nii.gz $OUTPUT_DIR/dti_V3.nii.gz -M)

# Calculate ALPS index
alps_L=$(echo "scale=6; ($x_proj_L + $x_assoc_L) / ($y_proj_L + $z_assoc_L)" | bc)
alps_R=$(echo "scale=6; ($x_proj_R + $x_assoc_R) / ($y_proj_R + $z_assoc_R)" | bc)
alps_mean=$(echo "scale=6; ($alps_L + $alps_R) / 2" | bc)

# Save results to CSV
echo "id,x_proj_L,x_assoc_L,y_proj_L,z_assoc_L,x_proj_R,x_assoc_R,y_proj_R,z_assoc_R,alps_L,alps_R,alps" > $OUTPUT_DIR/alps_results.csv
echo "$(basename $DWI_NIFTI .nii.gz),$x_proj_L,$x_assoc_L,$y_proj_L,$z_assoc_L,$x_proj_R,$x_assoc_R,$y_proj_R,$z_assoc_R,$alps_L,$alps_R,$alps_mean" >> $OUTPUT_DIR/alps_results.csv

echo "=========================================="
echo "Processing completed!"
echo "Results saved to: $OUTPUT_DIR/alps_results.csv"
echo "=========================================="