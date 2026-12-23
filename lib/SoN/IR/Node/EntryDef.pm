# ABOUTME: IR node for accessing a package (stash) variable in the Sea of Nodes graph.
# ABOUTME: Represents reads of package globals like $Foo::bar or %Foo::.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::Access;

class SoN::IR::Node::EntryDef :isa(SoN::IR::Node::Access) {
    field $package   :param :reader = '';
    field $symbol    :param :reader = '';

    # THE SIGIL IS PART OF THE IDENTITY, and it is REQUIRED -- there is no
    # sensible default.
    #
    # `_` alone names THREE different things in perl: the scalar `$_`, the
    # argument array `@_`, and the bareword `_` filetest handle (`-f _`, which
    # reuses the last stat buffer). A name-only identity hash-consed the first
    # two into ONE node -- measured, a single EntryDef(_) fed both a
    # `shift @_` Call and a RegexMatch subject. The same applies to any stash
    # holding one name under two sigils: `$g` and `@g` are unrelated variables.
    #
    # No default, deliberately: a default lets a construction site omit the
    # sigil and still hash-cons, which is exactly how the collision hid. A
    # sigil-less variable lookup should be impossible to express.
    field $sigil :param :reader;

    method operation() { 'EntryDef' }

    # THE CONTAINER'S METACLASS: the Impl class whose FETCH and STORE a read
    # or a store of it means. The defaults go by sigil; a variable perl
    # itself gives behaviour (its English.pm name, or SIG/ENV/INC) names
    # its own. Perl forces these names into main, so only main's are special.
    # The wire carries the bare name; a consumer maps it to its own package.
    my %SPECIAL = ( '$' => { '$' => 'PROCESS_ID', '<' => 'REAL_USER_ID', '!' => 'OS_ERROR', '/' => 'INPUT_RECORD_SEPARATOR' },
                    '%' => { SIG => 'SIG', ENV => 'ENV', INC => 'INC' } );
    my %DEFAULT = ( '$' => 'Scalar', '@' => 'Array', '%' => 'Hash' );
    method metaclass() {
        return ( $package eq 'main' && $SPECIAL{$sigil}{$symbol} ) || $DEFAULT{$sigil};
    }

    method content_hash() {
        return join('|', 'EntryDef', "package=$package",
            "sigil=$sigil", "symbol=$symbol", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::EntryDef');
