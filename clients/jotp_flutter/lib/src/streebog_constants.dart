part of 'streebog.dart';

// GOST R 34.11-2012 substitution, linear basis, and round constants.
const _piBytes =
    '/O7dEc9uMRb7xPraI8UETel38NuTLpm6FzbxuxTNX8H5GGVa4lzvIYEcPEKLAY5PBYQCruNq'
    'j6AGC+2Yf9TTH+s0LFHqyEir8ipoov06zsy1cA5WCAx2Er9yE0ect12HFaGWKRB7msfzkXhv'
    'nZ6ysTJ1GT3/NYp+bVTGgMO9DVff9SSpPqhDydd51vZ8IrkD4A/s3nqUsLzc6ChQTjMKSqeX'
    'YHMeAGJEGrg4gmSfJkGtRUaSJ15VL4yjpX1p1ZU7B1izQIasHfcwN2vkiNnnieEbg0lMP/j+'
    'jVOqkMrYhWEgcWekLSsJW8ubJdC+5WxSWaZ00ub0tMDRZq/COUtjtg==';
const _basisBytes =
    'g+COK0sxHGQb3QFWlmI4yDanAqwxxHCNbFMERWKV4AfYpgiKxDfdDq1REAmVbqccR6IgEjfc'
    'UziOWUAkbqWmcBjc9Z5PR4ukMKX3IZ6OC1VgV/NCIQEWqsCu+4RCAixJnUHrFYQEWJIngssq'
    'FQiwOU4Zi1QqEH1ynDILqFQg+uQodzKK2YZ9+VDuZAmvEfrvoMHIEkMi6cNdn40khkTPm7oj'
    'B0gRiIMraUYOkCING1bSjBw9RBo2rLkFOHqINGxFnqgQGGWMBlshTSAwygUMtkKaQGCJChhx'
    'hCmAwA8UMOIVUh2dHihg2SqkOic8UMCvVFV0TnignUOoquic8F0nhjjBk7qMZSEDcJ87aQXK'
    'QgbgI3bSComEDN1G7LkUDxUYp4zFbygeKjBTBZfeUDxUYKYKM6GgeKjAURRmX13wTZ1QiYoy'
    'qZzMrKAPCWRPJYVFXR4SyJ5KF4q6PCSNIZQuCWl4SAdCNVwS0vCQDoRquCS5/T0cFdRtSG/n'
    'ejgqtdqQjpiDGgEPtkYBLRs0Ah5xjAJaNmgEPOIFBLRs0Ah42QoIddi9EPCvFBDqrWcg/UMo'
    'IMlHzkDnhlBAj46BgNMRoGSHRrIHi0eDyBOMeQ4LjhuNJgXyHBYBNgdMCvk4LAJsDpgU73BY'
    'BNgcLSjD4LAIrThaUJvdfRBHcLSgK6f6II4=';
const _roundBytes =
    'B0Wm8lllgN0jTXTMNnR2BRXTYKQIKkKiAWlnkpHgfEv8xIV1jbhOcRbQRS5DdmovH3xlwIEv'
    'y+vp2soe2lsIsbebsSFwBHnmVs3L1xui3VXKpwrbwmG1XFiZ1hJrF7WaMQG1Fg9e1WGYKyMK'
    'cur+89e1cA9GneNPGi+dqYq1o2+yCroK9ZYemTHbeoZD9LbCCdtiYDc6ycGxnjWQ5A/i03t7'
    'KbEUderyix+cUl9e8QY1hD1qKPw5Cscvzius3HT1LtHjhLy+DCLxN+iToepTNL4DUpMzE7fY'
    'ddYD7YIs16k/NV5orRxynX08XDN+hY5I3eRxXaDhSPnSZhXos98f71f+bHz9WBdg9WPqqX6i'
    'VnoWGicjtwD/36P1OiVHF82/vf8PgNc1njVKEIYWHxwVf2MjqWwMQT+amUdHraxr6ktufWRG'
    'ekBo+jVPkDZyxXG/tsa+wmYf8gq0t5oct6b6z8aO8Jq0mn8YbKRCUfnEZi3AOTB6O8Okb9nT'
    'Oh2urk+uk9QUOk1WhojzSjyiTEUXNQQFSiiDaUcGNyyCLcWrkgnJk3oZMz5H08mHv+bHxp45'
    'VAkkv/6GrFHsxaruFg7H9B7nAr/UDX+k2ahRWTXCrDYvxKXRK43RaZAGm5LLK4n0msTbTTtE'
    'tIke3jaccfi3TkFBbgwCqucDp8mTTUJbH5vbWiODUURhcmAqH8uS3DgOVJwHppqKK3uxzrLb'
    'C0QKgIQJDeC3Vdk8JEKJJRs6fTreXxbs2JpMlJsiMRZUWo837ZxFmPvHtHTDtjsV0fqYNvRS'
    'djswbB56SzNprwJn558DYTMbiuH/H9t4iv8c50GJ8/PkskjlKjhSbwWApt6+qxst84HNpMpr'
    'XdhvwEpZot6Ybkd9Hc2678q5SOrvcR2KeWaEFCGAASBhB6vru2v62JT+WmPNxgIw+4nI79Ce'
    'zXsg1xvxSpK8SJkbstnVF/T6UijhiKqkHeeGzJEYne+AXZufITDUEiD4dx3fvDI8pM16sUkE'
    'sIAT0roxFvFn5443';
