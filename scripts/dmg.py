"""Finder window for Glance. Keep the icon centers aligned with installer.swift."""
format = 'UDZO'
files = ['build/release/Glance.app']
symlinks = {'Applications': '/Applications'}
icon = 'build/Glance.icns'
background = 'build/installer.tiff'
window_rect = ((180, 140), (600, 414))
icon_size = 104
text_size = 14
icon_locations = {'Glance.app': (155, 180), 'Applications': (445, 180)}
# Keep auxiliary files below the artwork when Finder shows hidden files.
icon_locations.update({'.background.tiff': (155, 555), '.VolumeIcon.icns': (445, 555)})
