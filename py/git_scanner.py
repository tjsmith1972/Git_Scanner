#!/usr/bin/env python3
"""
Git Repository Status Scanner
Scans a directory for Git repositories and reports on uncommitted changes and unpushed commits.
"""

import os
import subprocess
import sys
from datetime import datetime
from pathlib import Path
import argparse

class GitRepoScanner:
    def __init__(self, repos_directory):
        self.repos_directory = Path(repos_directory)
        self.report_data = {
            'scan_time': datetime.now(),
            'repos_scanned': 0,
            'repos_with_changes': 0,
            'repos_with_unpushed': 0,
            'repositories': []
        }
    
    def is_git_repo(self, path):
        """Check if a directory is a Git repository"""
        return (path / '.git').exists()
    
    def run_git_command(self, repo_path, command):
        """Run a git command in the specified repository"""
        try:
            result = subprocess.run(
                command,
                cwd=repo_path,
                capture_output=True,
                text=True,
                shell=True,
                timeout=30
            )
            return result.returncode == 0, result.stdout.strip(), result.stderr.strip()
        except subprocess.TimeoutExpired:
            return False, "", "Command timed out"
        except Exception as e:
            return False, "", str(e)
    
    def get_repo_status(self, repo_path):
        """Get comprehensive status information for a Git repository"""
        repo_info = {
            'path': str(repo_path),
            'name': repo_path.name,
            'has_changes': False,
            'has_unpushed': False,
            'current_branch': '',
            'uncommitted_files': [],
            'untracked_files': [],
            'unpushed_commits': [],
            'remote_info': {},
            'errors': []
        }
        
        # Get current branch
        success, output, error = self.run_git_command(repo_path, "git branch --show-current")
        if success:
            repo_info['current_branch'] = output
        else:
            repo_info['errors'].append(f"Failed to get current branch: {error}")
        
        # Get repository status
        success, output, error = self.run_git_command(repo_path, "git status --porcelain")
        if success:
            lines = output.split('\n') if output else []
            for line in lines:
                if line.strip():
                    status_code = line[:2]
                    filename = line[3:]
                    
                    if status_code.strip() == '??':
                        repo_info['untracked_files'].append(filename)
                    else:
                        repo_info['uncommitted_files'].append({
                            'status': status_code,
                            'file': filename,
                            'description': self.get_status_description(status_code)
                        })
            
            repo_info['has_changes'] = bool(repo_info['uncommitted_files'] or repo_info['untracked_files'])
        else:
            repo_info['errors'].append(f"Failed to get status: {error}")
        
        # Get remote information
        success, output, error = self.run_git_command(repo_path, "git remote -v")
        if success and output:
            remotes = {}
            for line in output.split('\n'):
                if line.strip():
                    parts = line.split()
                    if len(parts) >= 3:
                        remote_name = parts[0]
                        remote_url = parts[1]
                        remote_type = parts[2].strip('()')
                        if remote_name not in remotes:
                            remotes[remote_name] = {}
                        remotes[remote_name][remote_type] = remote_url
            repo_info['remote_info'] = remotes
        
        # Check for unpushed commits (only if we have remotes)
        if repo_info['remote_info'] and repo_info['current_branch']:
            # Try to get unpushed commits for the current branch
            for remote_name in repo_info['remote_info'].keys():
                remote_branch = f"{remote_name}/{repo_info['current_branch']}"
                
                # First, check if the remote branch exists
                success, output, error = self.run_git_command(
                    repo_path, 
                    f"git rev-parse --verify {remote_branch}"
                )
                
                if success:
                    # Get commits that are ahead of remote
                    success, output, error = self.run_git_command(
                        repo_path,
                        f"git log {remote_branch}..HEAD --oneline"
                    )
                    
                    if success and output:
                        commits = []
                        for line in output.split('\n'):
                            if line.strip():
                                commits.append(line.strip())
                        
                        if commits:
                            repo_info['unpushed_commits'] = commits
                            repo_info['has_unpushed'] = True
                            break
                else:
                    # Remote branch doesn't exist, check if we have any commits
                    success, output, error = self.run_git_command(
                        repo_path,
                        "git log --oneline"
                    )
                    
                    if success and output:
                        commits = output.split('\n')
                        repo_info['unpushed_commits'] = [f"All commits (remote branch doesn't exist): {len(commits)} commits"]
                        repo_info['has_unpushed'] = True
                        break
        
        return repo_info
    
    def get_status_description(self, status_code):
        """Convert Git status codes to human-readable descriptions"""
        descriptions = {
            'M ': 'Modified (staged)',
            ' M': 'Modified (not staged)',
            'MM': 'Modified (staged and unstaged)',
            'A ': 'Added (staged)',
            ' A': 'Added (not staged)',
            'D ': 'Deleted (staged)',
            ' D': 'Deleted (not staged)',
            'R ': 'Renamed (staged)',
            'C ': 'Copied (staged)',
            '??': 'Untracked',
            '!!': 'Ignored'
        }
        return descriptions.get(status_code, f'Unknown status: {status_code}')
    
    def scan_repositories(self):
        """Scan all repositories in the specified directory"""
        if not self.repos_directory.exists():
            raise FileNotFoundError(f"Directory not found: {self.repos_directory}")
        
        print(f"Scanning repositories in: {self.repos_directory}")
        
        # Find all Git repositories
        for item in self.repos_directory.iterdir():
            if item.is_dir() and self.is_git_repo(item):
                print(f"Scanning: {item.name}")
                repo_info = self.get_repo_status(item)
                self.report_data['repositories'].append(repo_info)
                self.report_data['repos_scanned'] += 1
                
                if repo_info['has_changes']:
                    self.report_data['repos_with_changes'] += 1
                
                if repo_info['has_unpushed']:
                    self.report_data['repos_with_unpushed'] += 1
        
        # Sort repositories by name
        self.report_data['repositories'].sort(key=lambda x: x['name'].lower())
    
    def generate_report(self, output_file='git_status_report.txt'):
        """Generate a detailed text report"""
        with open(output_file, 'w', encoding='utf-8') as f:
            # Header
            f.write("=" * 80 + "\n")
            f.write("GIT REPOSITORY STATUS REPORT\n")
            f.write("=" * 80 + "\n")
            f.write(f"Generated: {self.report_data['scan_time'].strftime('%Y-%m-%d %H:%M:%S')}\n")
            f.write(f"Scanned Directory: {self.repos_directory}\n")
            f.write(f"Total Repositories: {self.report_data['repos_scanned']}\n")
            f.write(f"Repositories with Changes: {self.report_data['repos_with_changes']}\n")
            f.write(f"Repositories with Unpushed Commits: {self.report_data['repos_with_unpushed']}\n")
            f.write("\n")
            
            # Summary Section
            f.write("SUMMARY\n")
            f.write("-" * 40 + "\n")
            
            repos_needing_attention = [r for r in self.report_data['repositories'] 
                                     if r['has_changes'] or r['has_unpushed']]
            
            if repos_needing_attention:
                f.write("Repositories needing attention:\n")
                for repo in repos_needing_attention:
                    status_items = []
                    if repo['has_changes']:
                        status_items.append("uncommitted changes")
                    if repo['has_unpushed']:
                        status_items.append("unpushed commits")
                    f.write(f"  • {repo['name']}: {', '.join(status_items)}\n")
            else:
                f.write("✓ All repositories are up to date!\n")
            
            f.write("\n")
            
            # Detailed Section
            f.write("DETAILED REPOSITORY STATUS\n")
            f.write("-" * 40 + "\n")
            
            for repo in self.report_data['repositories']:
                f.write(f"\n📁 {repo['name']}\n")
                f.write(f"   Path: {repo['path']}\n")
                f.write(f"   Branch: {repo['current_branch'] or 'Unknown'}\n")
                
                # Remote information
                if repo['remote_info']:
                    f.write("   Remotes:\n")
                    for remote_name, remote_urls in repo['remote_info'].items():
                        for url_type, url in remote_urls.items():
                            f.write(f"     {remote_name} ({url_type}): {url}\n")
                else:
                    f.write("   Remotes: None configured\n")
                
                # Uncommitted changes
                if repo['uncommitted_files']:
                    f.write("   📝 Uncommitted Changes:\n")
                    for file_info in repo['uncommitted_files']:
                        f.write(f"     {file_info['status']} {file_info['file']} ({file_info['description']})\n")
                
                # Untracked files
                if repo['untracked_files']:
                    f.write("   ❓ Untracked Files:\n")
                    for filename in repo['untracked_files']:
                        f.write(f"     ?? {filename}\n")
                
                # Unpushed commits
                if repo['unpushed_commits']:
                    f.write("   ⬆️  Unpushed Commits:\n")
                    for commit in repo['unpushed_commits']:
                        f.write(f"     {commit}\n")
                
                # Status summary
                if not repo['has_changes'] and not repo['has_unpushed']:
                    f.write("   ✓ Repository is clean and up to date\n")
                
                # Errors
                if repo['errors']:
                    f.write("   ⚠️  Errors:\n")
                    for error in repo['errors']:
                        f.write(f"     {error}\n")
                
                f.write("   " + "-" * 60 + "\n")
            
            # Action Items Section
            f.write("\nRECOMMENDED ACTIONS\n")
            f.write("-" * 40 + "\n")
            
            action_count = 0
            for repo in self.report_data['repositories']:
                if repo['has_changes'] or repo['has_unpushed']:
                    action_count += 1
                    f.write(f"\n{action_count}. {repo['name']}:\n")
                    
                    if repo['uncommitted_files'] or repo['untracked_files']:
                        f.write("   To commit changes:\n")
                        f.write(f"     cd \"{repo['path']}\"\n")
                        if repo['untracked_files']:
                            f.write("     git add .  # Add untracked files\n")
                        f.write("     git add -A  # Stage all changes\n")
                        f.write("     git commit -m \"Your commit message\"\n")
                    
                    if repo['has_unpushed']:
                        f.write("   To push commits:\n")
                        f.write(f"     cd \"{repo['path']}\"\n")
                        if repo['current_branch']:
                            f.write(f"     git push origin {repo['current_branch']}\n")
                        else:
                            f.write("     git push\n")
            
            if action_count == 0:
                f.write("No actions needed - all repositories are up to date!\n")
        
        print(f"Report generated: {output_file}")

def main():
    parser = argparse.ArgumentParser(description='Scan Git repositories for uncommitted changes and unpushed commits')
    parser.add_argument('directory', nargs='?', default='.', 
                       help='Directory containing Git repositories (default: current directory)')
    parser.add_argument('-o', '--output', default='git_status_report.txt',
                       help='Output file name (default: git_status_report.txt)')
    
    args = parser.parse_args()
    
    try:
        scanner = GitRepoScanner(args.directory)
        scanner.scan_repositories()
        scanner.generate_report(args.output)
        
        print(f"\nScan complete!")
        print(f"Repositories scanned: {scanner.report_data['repos_scanned']}")
        print(f"Repositories with changes: {scanner.report_data['repos_with_changes']}")
        print(f"Repositories with unpushed commits: {scanner.report_data['repos_with_unpushed']}")
        
    except Exception as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)

if __name__ == "__main__":
    main()
