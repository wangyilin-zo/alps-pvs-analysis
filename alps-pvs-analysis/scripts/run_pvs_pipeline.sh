#!/bin/bash
# ============================================================
# PVS (Perivascular Space) Segmentation Pipeline
# Based on Sepehrband et al. methodology
# Dependencies: FreeSurfer, FSL, MRtrix3, QIT
# ============================================================

# Exit on error
set -e

# ============================================================
# User Configuration (modify as needed)
# ============================================================

# Input files
SUBJECT_ID=$1         # Subject ID
SESSION=$2            # Scanning session
T1_IMAGE=$3           # Preprocessed T1-weighted image
BRAIN_MASK=$4         # Brain tissue mask
ASEG_FILE=$5          # FreeSurfer aseg.mgz file
WM_MASK=$6            # White matter mask
WMH_MASK=$7           # White matter hyperintensity mask
QIT_PATH=${8:-qit}    # QIT command path (default: qit)
OUTPUT_DIR=${9:-pvs_output}  # Output directory

# Check input arguments
if [ $# -lt 7 ]; then
    echo "Usage: $0 <subject_id> <session> <T1.nii.gz> <brain_mask.nii.gz> <aseg.mgz> <wm_mask.nii.gz> <wmh_mask.nii.gz> [qit_path] [output_dir]"
    echo "Example: $0 sub-001 01 T1w_preproc.nii.gz brain_mask.nii.gz aseg.mgz wm_mask.nii.gz wmh_mask.nii.gz"
    exit 1
fi

# Create output directory
mkdir -p $OUTPUT_DIR

echo "=========================================="
echo "Processing PVS for: $SUBJECT_ID (Session: $SESSION)"
echo "Output directory: $OUTPUT_DIR"
echo "=========================================="

# ============================================================
# Step 1: Convert FreeSurfer aseg to T1 space
# ============================================================
echo "Step 1: Converting FreeSurfer aseg to T1 space..."

# Convert aseg.mgz to NIfTI in T1 space
mri_convert $ASEG_FILE $OUTPUT_DIR/${SUBJECT_ID}_space-T1_aseg.nii.gz

# ============================================================
# Step 2: Create FreeSurfer WMH mask (label 77)
# ============================================================
echo "Step 2: Creating FreeSurfer WMH mask..."

if [[ ! -f "$OUTPUT_DIR/${SUBJECT_ID}_space-T1_aseg.nii.gz" ]]; then
    echo "Converting aseg.mgz to NIfTI..."
    mri_convert $ASEG_FILE $OUTPUT_DIR/${SUBJECT_ID}_space-T1_aseg.nii.gz
fi

fslmaths $OUTPUT_DIR/${SUBJECT_ID}_space-T1_aseg.nii.gz \
         -thr 77 -uthr 77 \
         $OUTPUT_DIR/${SUBJECT_ID}_desc-freesurferwmh_mask.nii.gz

# ============================================================
# Step 3: Create final filtering mask
# ============================================================
echo "Step 3: Creating final filtering mask..."

# Combine white matter mask with WMH exclusion
fslmaths $WM_MASK -bin $OUTPUT_DIR/temp_wm_bin.nii.gz

# Remove WMH from white matter mask
fslmaths $OUTPUT_DIR/temp_wm_bin.nii.gz \
         -sub $OUTPUT_DIR/${SUBJECT_ID}_desc-freesurferwmh_mask.nii.gz \
         $OUTPUT_DIR/${SUBJECT_ID}_desc-finalfiltering_mask.nii.gz

# Clean up temporary files
rm -f $OUTPUT_DIR/temp_wm_bin.nii.gz

# ============================================================
# Step 4: Apply Frangi vesselness filtering
# ============================================================
echo "Step 4: Applying Frangi vesselness filtering..."

# QIT Frangi filter - optimized for dark signals (PVS appear hypointense on T1)
$QIT_PATH VolumeFilterFrangi \
    --input $T1_IMAGE \
    --output $OUTPUT_DIR/${SUBJECT_ID}_vesselnessmap.nii.gz \
    --dark 1 \
    --mask $OUTPUT_DIR/${SUBJECT_ID}_desc-finalfiltering_mask.nii.gz

# ============================================================
# Step 5: Threshold vesselness map
# ============================================================
echo "Step 5: Thresholding vesselness map (threshold=0.0023)..."

THRESHOLD=0.0023
fslmaths $OUTPUT_DIR/${SUBJECT_ID}_vesselnessmap.nii.gz \
         -thr $THRESHOLD \
         $OUTPUT_DIR/${SUBJECT_ID}_desc-thresholded_vesselnessmap.nii.gz

# ============================================================
# Step 6: Clustering and size filtering (remove clusters < 5 voxels)
# ============================================================
echo "Step 6: Clustering and size filtering..."

# Cluster the thresholded map
cluster --in=$OUTPUT_DIR/${SUBJECT_ID}_desc-thresholded_vesselnessmap.nii.gz \
        --thresh=0.5 \
        --oindex=$OUTPUT_DIR/${SUBJECT_ID}_cluster_index.nii.gz \
        --olist=$OUTPUT_DIR/${SUBJECT_ID}_cluster_list.txt

# Keep clusters with size >= 5 voxels
# This is a simplified approach; for more precise filtering, use fslmaths with cluster information
MIN_CLUSTER_SIZE=5

# Alternative: Use fslcluster (if available)
if command -v fslcluster &> /dev/null; then
    fslcluster \
        -i $OUTPUT_DIR/${SUBJECT_ID}_desc-thresholded_vesselnessmap.nii.gz \
        -t 0.5 \
        -o $OUTPUT_DIR/${SUBJECT_ID}_clustered.nii.gz \
        --minextent=$MIN_CLUSTER_SIZE
    mv $OUTPUT_DIR/${SUBJECT_ID}_clustered.nii.gz $OUTPUT_DIR/${SUBJECT_ID}_desc-PVS_mask.nii.gz
else
    # Simplified: just use thresholded map as final (without cluster filtering)
    cp $OUTPUT_DIR/${SUBJECT_ID}_desc-thresholded_vesselnessmap.nii.gz \
       $OUTPUT_DIR/${SUBJECT_ID}_desc-PVS_mask.nii.gz
fi

# ============================================================
# Step 7: Calculate PVS statistics
# ============================================================
echo "Step 7: Calculating PVS statistics..."

# Calculate PVS volume (number of voxels)
PVS_VOLUME=$(fslstats $OUTPUT_DIR/${SUBJECT_ID}_desc-PVS_mask.nii.gz -V | awk '{print $1}')

# Calculate brain volume
BRAIN_VOLUME=$(fslstats $BRAIN_MASK -V | awk '{print $1}')

# Calculate PVS fraction
if [ "$BRAIN_VOLUME" -gt 0 ]; then
    PVS_FRACTION=$(echo "scale=10; $PVS_VOLUME / $BRAIN_VOLUME" | bc)
else
    PVS_FRACTION=0
fi

# Save results to CSV
echo "subject_id,session,pvs_volume_voxels,brain_volume_voxels,pvs_fraction" > $OUTPUT_DIR/pvs_stats.csv
echo "$SUBJECT_ID,$SESSION,$PVS_VOLUME,$BRAIN_VOLUME,$PVS_FRACTION" >> $OUTPUT_DIR/pvs_stats.csv

# ============================================================
# Step 8: Clean up intermediate files (optional)
# ============================================================
echo "Step 8: Cleaning up intermediate files..."

# Uncomment the following lines to remove intermediate files
# rm -f $OUTPUT_DIR/${SUBJECT_ID}_cluster_index.nii.gz
# rm -f $OUTPUT_DIR/${SUBJECT_ID}_cluster_list.txt
# rm -f $OUTPUT_DIR/${SUBJECT_ID}_vesselnessmap.nii.gz

echo "=========================================="
echo "PVS processing completed!"
echo "Results saved to: $OUTPUT_DIR/pvs_stats.csv"
echo "PVS mask saved to: $OUTPUT_DIR/${SUBJECT_ID}_desc-PVS_mask.nii.gz"
echo "=========================================="
