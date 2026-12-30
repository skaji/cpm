use v5.24;
use warnings;
use experimental qw(signatures lexical_subs);

use CPAN::Meta;
use Cwd qw(getcwd);
use File::Path qw(mkpath);
use File::Temp qw(tempdir);
use Test::More;
use App::cpm::Builder::Static;

my $cwd = getcwd;
my $tmpdir = tempdir CLEANUP => 1;
chdir $tmpdir or die "chdir $tmpdir: $!";
END { chdir $cwd if defined $cwd }

my sub spew ($file, $content) {
    open my $fh, ">", $file or die "$file: $!";
    print {$fh} $content;
    close $fh;
}

{
    package Ctx;
    sub new ($class) { bless {}, $class }
    sub run_command ($self, $cmd, $timeout) { $cmd->() }
    sub log ($self, @) { }
}

subtest scripts_and_share_files => sub () {
    mkpath ["lib/Foo", "script", "share", "module-share/Foo-Bar"];
    spew "lib/Foo/Bar.pm", "package Foo::Bar;\n1;\n";
    spew "script/foo", "#!perl\n1;\n";
    spew "share/x.txt", "dist share\n";
    spew "module-share/Foo-Bar/z.txt", "module share\n";

    my $meta = CPAN::Meta->create({
        name => "Foo-Bar",
        version => "0.01",
        abstract => "test",
        author => ["test"],
        license => ["perl_5"],
        dynamic_config => 0,
        release_status => "stable",
        x_static_install => 1,
        "meta-spec" => { version => 2 },
    });

    my $builder = App::cpm::Builder::Static->new(
        distfile => "Foo-Bar-0.01.tar.gz",
        directory => $tmpdir,
        meta => $meta,
        provides => [],
    );
    my $ctx = Ctx->new;
    ok $builder->configure($ctx, [], []);
    ok eval { $builder->build($ctx, [], []) }, "build succeeds" or diag $@;

    if ($^O eq "MSWin32") {
        ok -f "blib/script/foo.bat", "Windows batch wrapper";
    } else {
        ok -x "blib/script/foo", "executable script";
    }
    ok -f "blib/lib/auto/share/dist/Foo-Bar/x.txt", "dist share file";
    ok -f "blib/lib/auto/share/module/Foo-Bar/z.txt", "module share file";
    ok !-e "blib/lib/auto/share/dist/module-share", "module-share files are not copied into dist share";
};

done_testing;
