"""Validation des saisies de l'ecran Extraction > Grosses tables (hors ligne)."""
import importlib.util
import os

import pytest

# Chargement du module seul : le paquet api importe toutes les routes (dependances serveur).
_PATH = os.path.join(os.path.dirname(__file__), '..', 'api', 'grosses_tables.py')
_spec = importlib.util.spec_from_file_location('grosses_tables_module', _PATH)
_module = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_module)
_bornes, _table = _module._bornes, _module._table


def test_table_normalisee_et_controlee():
    assert _table(' cosp ') == 'COSP'
    assert _table('/BIC/AZ') == '/BIC/AZ'
    for mauvais in ('', 'COSP; DROP', "CO'SP", 'X' * 31):
        with pytest.raises(ValueError):
            _table(mauvais)


def test_bornes_triees_dedoublonnees_sans_apostrophe():
    assert _bornes(['2002', ' 2000', '2001', '2000', '']) == ['2000', '2001', '2002']
    for mauvais in ([], [''], ["20'01"], [str(i) for i in range(201)], ['x' * 41]):
        with pytest.raises(ValueError):
            _bornes(mauvais)
