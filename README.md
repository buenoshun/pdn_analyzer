# pdn_analyzer
power distribution network analyzer
Created by Istvan Nagy

This app lets us model a digital board power fail in frequency domain.
The model includes a lumped or S-parameter based VRM model, liumped capacitor bank models and the load ASIC (as a current source).
It displays target impedance, PDN impedance profile, and rogue wave amplitudes.
Rogue waves are computed in two ways, with MTT and with a true linear RPT algorithm.
We can also simulate capacitor mounting inductances using the built-in 3D Quasi statis field solver.
