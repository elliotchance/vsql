# Configuration file for the Sphinx documentation builder.
#
# This file only contains a selection of the most common options. For a full
# list see the documentation:
# https://www.sphinx-doc.org/en/master/usage/configuration.html

# -- Path setup --------------------------------------------------------------

# If extensions (or modules to document with autodoc) are in another directory,
# add these directories to sys.path here. If the directory is relative to the
# documentation root, use os.path.abspath to make it absolute, like shown here.
#
# import os
# import sys
# sys.path.insert(0, os.path.abspath('.'))


# -- Project information -----------------------------------------------------

project = 'vsql'
copyright = '2022, Elliot Chance'
author = 'Elliot Chance'


# -- General configuration ---------------------------------------------------

# Add any Sphinx extension module names here, as strings. They can be
# extensions coming with Sphinx (named 'sphinx.ext.*') or your custom
# ones.
extensions = [
    'sphinx.ext.autosectionlabel',
]

# A heading can be linked to with :ref:`page:Heading`, such as
# :ref:`functions-arithmetic:ABS`, without a label of its own.
autosectionlabel_prefix_document = True

# Pygments' V lexer can't lex some valid V, such as a $ in string
# interpolation ('${x}'). Sphinx warns and highlights the block in relaxed
# mode, which is fine, but the warning would fail the build (-W).
suppress_warnings = ['misc.highlighting_failure']

# Add any paths that contain templates here, relative to this directory.
templates_path = ['_templates']

# List of patterns, relative to source directory, that match files and
# directories to ignore when looking for source files.
# This pattern also affects html_static_path and html_extra_path.
exclude_patterns = ['_build', 'Thumbs.db', '.DS_Store']


# -- Options for HTML output -------------------------------------------------

# The theme to use for HTML and HTML Help pages.  See the documentation for
# a list of builtin themes.
#
html_theme = 'sphinx_rtd_theme'

# Add any paths that contain custom static files (such as style sheets) here,
# relative to this directory. They are copied after the builtin static files,
# so a file named "default.css" will overwrite the builtin "default.css".
html_static_path = ['_static']

# use index.rst instead of contents.rst:
master_doc = 'index'

# Pygments has no lexer for V ("v" is Verilog, which fails on "$" and stops the
# build), so V is highlighted as Go, with V's single quoted strings (which can
# have ${...} in them), keywords and other operators.
from pygments.lexer import inherit, words
from pygments.lexers.go import GoLexer
from pygments.token import Keyword, Operator, String


class VLexer(GoLexer):
    name = 'V'
    aliases = ['v']
    filenames = ['*.v']

    tokens = {
        'root': [
            (r"'(\\\\|\\'|[^'])*'", String),
            (words(('as', 'assert', 'const', 'defer', 'enum', 'fn', 'in', 'is',
                    'module', 'mut', 'none', 'or', 'pub', 'spawn', 'unsafe'),
                   suffix=r'\b'), Keyword),
            (r'[?@$]', Operator),
            inherit,
        ],
    }


# The entries of the V API reference (docs/v-api.rst, generated
# by scripts/generate-v-client-library-docs.vsh). Sphinx has no V domain, so
# these are object types with a V signature, such as
# ".. vfunc:: pub fn (mut c Connection) query(stmt string) !Result", which can
# be linked with :vconst:, :vfunc: (such as :vfunc:`Connection.query`),
# :vtype: and :vfield: (such as :vfield:`Connection.warnings`).
import os
import re
import sys

from docutils import nodes
from sphinx import addnodes
from sphinx.roles import XRefRole
from sphinx.util import logging

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compliance_counts

V_NAME = re.compile(
    r'\b(?:fn\s+(?:\((?P<receiver>[^)]*)\)\s*)?|struct\s+|enum\s+|type\s+'
    r'|interface\s+|const\s+)(?P<name>[A-Za-z_]\w*)')


def add_annotation(signode, text):
    # A space at the start or end of an annotation would be lost, so it's a
    # desc_sig_space instead.
    if text.startswith(' '):
        signode += addnodes.desc_sig_space()
    if text.strip():
        signode += addnodes.desc_annotation(text.strip(), text.strip())
    if text.endswith(' ') and text.strip():
        signode += addnodes.desc_sig_space()


def parse_v_signature(env, sig, signode):
    m = V_NAME.search(sig)
    if not m:
        signode += addnodes.desc_name(sig, sig)
        return sig
    name = m.group('name')
    add_annotation(signode, sig[:m.start('name')])
    signode += addnodes.desc_name(name, name)
    add_annotation(signode, sig[m.end('name'):])
    if m.group('receiver'):
        return m.group('receiver').split()[-1].lstrip('&*') + '.' + name
    return name


def parse_v_field(env, sig, signode):
    # ".. vfield:: Connection.warnings []IError" shows "warnings []IError".
    target, _, rest = sig.partition(' ')
    name = target.rpartition('.')[2]
    signode += addnodes.desc_name(name, name)
    add_annotation(signode, ' ' + rest if rest else '')
    return target


# Inline literals in the docs that name something in the V API (such as
# ``vsql.open()``, ``Connection.query()`` or ``page_size``) are linked to its
# entry, so the hand-written docs don't need roles. "vsql." and the arguments
# are ignored. A qualified name (such as ``Connection.query()`` or
# ``vsql.open()``) is linked on any page. On the V pages, a function, type or
# constant can also be named on its own, and so can a field or method with "_"
# in its name, but only if just one entry has that name (so ``query`` and
# ``name`` aren't linked). Elsewhere a name on its own is too often something
# else, such as the PostgreSQL function ``current_schema()`` or a type of
# another language. A call that starts with "vsql."
# (such as ``vsql.open()``) but isn't in the V API is a warning (an error with
# -W). Other literals (such as ``vsql.c``) are left as they are.
V_OBJECT_TYPES = ('vconst', 'vfunc', 'vtype', 'vfield')
V_PAGES = ('language-v', 'v-api', 'v-orm')
V_LITERAL = re.compile(
    r'^(?:vsql\.)?([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)(?:\(.*\))?[!?]?$')
logger = logging.getLogger(__name__)


def link_v_literals(app, doctree, fromdocname):
    if fromdocname in ('libvsql.h', 'embedded-sql-c', 'sql-client-modules') or (
            fromdocname.startswith('language-') and fromdocname not in V_PAGES):
        return
    qualified_only = fromdocname not in V_PAGES
    targets = {}
    short = {}
    for (objtype, name), (docname, anchor) in app.env.get_domain('std').objects.items():
        if objtype not in V_OBJECT_TYPES:
            continue
        targets[name] = (docname, anchor)
        member = name.rpartition('.')[2]
        if '.' not in name or '_' in member:
            short.setdefault(member, []).append(name)
    for literal in list(doctree.findall(nodes.literal)):
        if isinstance(literal.parent, nodes.reference) or 'xref' in literal['classes']:
            continue
        text = literal.astext()
        m = V_LITERAL.match(text)
        if not m:
            continue
        name = m.group(1)
        if qualified_only and not text.startswith('vsql.') and '.' not in name:
            continue
        if name not in targets:
            found = short.get(name, [])
            if len(found) != 1:
                if text.startswith('vsql.') and '(' in text:
                    logger.warning('%s isn\'t in the V API', text, location=literal)
                continue
            name = found[0]
        docname, anchor = targets[name]
        uri = app.builder.get_relative_uri(fromdocname, docname) + '#' + anchor
        ref = nodes.reference('', '', internal=True, refuri=uri)
        literal.replace_self(ref)
        ref.append(literal)


class AliasRole(XRefRole):
    """:alias:`CEILING <functions-rounding:CEILING>` is a :ref: in italics, for
    a function that's another name for another function (see
    docs/functions-index.rst and scripts/check-function-index.vsh)."""

    def run(self):
        # It's resolved the same as a :ref:.
        self.name = 'std:ref'
        return super().run()


def features_role(name, rawtext, text, lineno, inliner, options={}, content=[]):
    """:features:`2 mandatory` is the number of mandatory features of Part 2 that
    vsql supports, such as "143 of 163". It counts the rows of the page of the
    part (see docs/compliance_counts.py)."""
    part, _, kind = text.partition(' ')
    if part not in compliance_counts.PARTS or kind not in compliance_counts.KINDS:
        message = inliner.reporter.error(
            f'"{text}" is not a part and "mandatory" or "optional"', line=lineno)
        return [inliner.problematic(rawtext, rawtext, message)], [message]
    # The page with the count is built again when the table changes.
    inliner.document.settings.env.note_dependency(str(compliance_counts.page(part)))
    supported, total = compliance_counts.count(part, kind)
    count = f'{supported} of {total}'
    return [nodes.strong(count, count)], []


def setup(app):
    app.add_role('features', features_role)
    app.add_role('alias', AliasRole(lowercase=True, innernodeclass=nodes.emphasis,
                                    warn_dangling=True))
    app.add_lexer('v', VLexer)
    for objtype, label in [('vconst', 'V constant'), ('vfunc', 'V function'),
                           ('vtype', 'V type')]:
        app.add_object_type(objtype, objtype, 'single: %s (' + label + ')',
                            parse_node=parse_v_signature)
    app.add_object_type('vfield', 'vfield', 'single: %s (V field)',
                        parse_node=parse_v_field)
    app.connect('doctree-resolved', link_v_literals)
