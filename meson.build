project('iapdeck',
  version: '0.2.0',
  meson_version: '>= 1.0.0',
  license: 'Apache-2.0',
)

app_id = 'io.github.bgzhangg.IapDeck'
pkgdatadir = get_option('prefix') / get_option('datadir') / meson.project_name()

python = import('python').find_installation('python3')

# Paquete Python: se instala tal cual en share/iapdeck/ y el lanzador lo añade a sys.path.
install_subdir('iapdeck',
  install_dir: pkgdatadir,
  exclude_directories: ['__pycache__', 'ui/__pycache__'],
)

launcher = configure_file(
  input: 'data/iapdeck.in',
  output: 'iapdeck',
  configuration: {
    'PYTHON': python.full_path(),
    'PKGDATADIR': pkgdatadir,
  },
)
install_data(launcher,
  install_dir: get_option('bindir'),
  install_mode: 'rwxr-xr-x',
)

subdir('data')

if get_option('tests')
  pytest = find_program('pytest', 'pytest-3', required: false)
  if pytest.found()
    test('pytest', pytest,
      args: ['-q', meson.project_source_root() / 'tests'],
      env: {'PYTHONPATH': meson.project_source_root()},
    )
  endif
endif

gnome = import('gnome')
gnome.post_install(gtk_update_icon_cache: true, update_desktop_database: true)
